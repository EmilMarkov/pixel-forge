@tool
class_name PFPoseLibrary
extends RefCounted
## Художественная библиотека ключевых поз и клипов Pixel Forge v3.1 (25 авторских клипов + 4 аддитивных):
## - Откалиброванная естественная человеческая пластика и вестибулярная стабилизация головы:
##   * Спокойная, плавная локомоция (animation_fps = 0.0 -> без 16 Гц подёргиваний тела и головы!);
##   * Естественный шаг (stride 62px для бега, 42px для ходьбы) и умеренный вертикальный ход центра масс (~2px);
##   * Голова стабильно держит горизонт (lean - head ≈ 0..3°), без «адреналинового» кивания;
##   * Резкие акценты (Frame Hold / 20–24 FPS) сохранены строго там, где нужны — в атаках, ударах и тяжёлых приземлениях!
## - 3 чётко различающихся стиля характера движения:
##   * "agile_tuner"    — собранный, подвижный, пластичный бег и чёткие удары;
##   * "heavy_watchman" — тяжёлый, неторопливый, массивная поступь и внушительный замах;
##   * "balanced"       — классическая естественная пластика.

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


static func get_clip_names() -> Array[String]:
	return [
		"idle", "walk", "run", "start_walk", "start_run", "stop", "turn", "crouch",
		"jump_anticipation", "jump_takeoff", "jump_rise", "jump_apex", "fall",
		"soft_landing", "heavy_landing", "dash", "dash_recovery",
		"attack_anticipation", "attack_action", "attack_recovery", "strike", "strike_air",
		"hurt", "stagger", "death", "interaction",
		"add_breath", "add_land_impact", "add_hurt_flinch", "add_turn_lean",
	]


static func get_style_clips(style: String = "agile_tuner") -> Dictionary:
	var st: String = style if style in ["agile_tuner", "heavy_watchman", "balanced"] else "agile_tuner"
	if not _cache.has(st):
		_cache[st] = _build_library_for_style(st)
	return _cache[st] as Dictionary


static func get_clip(clip_name: String, style: String = "agile_tuner") -> PFPixelPoseClip:
	var lib: Dictionary = get_style_clips(style)
	if lib.has(clip_name):
		return lib[clip_name] as PFPixelPoseClip
	return lib.get("idle", null) as PFPixelPoseClip


static func sample_clip(clip_name: String, t_01: float, style: String = "agile_tuner") -> PFPixelPose:
	var c: PFPixelPoseClip = get_clip(clip_name, style)
	if c == null:
		return PFPixelPose.new()
	return c.sample(t_01, false)


static func register_all_to(animator: PFLayeredAnimator2D, style: String = "agile_tuner") -> void:
	if animator == null:
		return
	var lib: Dictionary = get_style_clips(style)
	for k in lib.keys():
		animator.register_pose_clip(lib[k] as PFPixelPoseClip)


static func _make_pose(
	lean: float, crouch_v: float, bob_v: float, head: float,
	leg_n: Vector3, leg_f: Vector3,
	arm_n: Vector2, arm_f: Vector2,
	item_ang: float,
	cn: float, cf: float,
	ik_n: float = -1.0, ik_f: float = -1.0,
	pv_n: float = 0.0, pv_f: float = 0.0,
	shrug: float = 0.0, pshift: Vector2 = Vector2.ZERO,
	c_flare: float = 1.4, c_lift: float = 0.0, c_sway: float = 0.0,
	h_lag: Vector2 = Vector2.ZERO, sec_w: float = 1.0,
	smear_a: float = 0.0, smear_arc: float = 75.0,
	glow: float = 0.45, root_off: Vector2 = Vector2.ZERO,
	blink_v: bool = false
) -> PFPixelPose:
	var p := PFPixelPose.new()
	p.lean_deg = lean
	p.crouch = crouch_v
	p.bob = bob_v
	p.head_deg = head
	p.leg_near = leg_n
	p.leg_far = leg_f
	p.arm_near = arm_n
	p.arm_far = arm_f
	p.item_angle_deg = item_ang
	p.contact_near = clampf(cn, 0.0, 1.0)
	p.contact_far = clampf(cf, 0.0, 1.0)
	p.foot_ik_weight_near = p.contact_near if ik_n < 0.0 else clampf(ik_n, 0.0, 1.0)
	p.foot_ik_weight_far = p.contact_far if ik_f < 0.0 else clampf(ik_f, 0.0, 1.0)
	p.foot_pivot_near = pv_n
	p.foot_pivot_far = pv_f
	p.shoulder_shrug = shrug
	p.pelvis_shift = pshift
	p.cloth_flare = c_flare
	p.cloth_lift = c_lift
	p.cloth_sway = c_sway
	p.hair_lag = h_lag
	p.secondary_weight = sec_w
	p.smear_alpha = smear_a
	p.smear_arc_deg = smear_arc
	p.accent_glow = glow
	p.root_offset = root_off
	p.blink = blink_v
	return p


static func _build_library_for_style(style: String) -> Dictionary:
	var heavy: bool = (style == "heavy_watchman")
	var agile: bool = (style == "agile_tuner")
	# Локомоция всегда плавная (0.0 = 60 FPS интерполяция без дёргания головы и торса!),
	# а боевые акценты используют чёткий художественный тайминг 20–24 FPS + Frame Hold!
	var fps_action: float = 16.0 if heavy else 24.0
	var w_bias: float = 1.25 if heavy else (0.92 if agile else 1.0)
	var item_rest: float = 22.0 if heavy else 32.0

	var lib: Dictionary = {}

	# ------------------------------------------------------------------ 1. IDLE (спокойное C¹ дыхание, стабильная голова)
	var c_idle := PFPixelPoseClip.new()
	c_idle.clip_name = "idle"
	c_idle.duration = 3.2 if heavy else 2.8
	c_idle.loop = true
	c_idle.animation_fps = 0.0
	c_idle.ease_curve = "cubic_hermite"
	var id_lean: float = 4.2 if heavy else 1.8
	var id0 := _make_pose(id_lean, 0.7 * w_bias, 0.0, id_lean,
		Vector3(-12.0 if heavy else -10.5, 8.0 if heavy else 6.0, 0.0), Vector3(16.0 if heavy else 14.5, 9.0 if heavy else 7.0, 0.0),
		Vector2(-8.0 if heavy else -6.0, 26.0 if heavy else 22.0), Vector2(20.0 if heavy else 18.0, 18.0 if heavy else 16.0), item_rest, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, 0.0, Vector2(-0.3, 0.0), 1.3, 0.0, 0.15, Vector2(0.0, 0.0))
	var id1 := _make_pose(id_lean + 0.7, 1.05 * w_bias, 0.35, id_lean + 0.5,
		Vector3(-12.2 if heavy else -10.7, 9.0 if heavy else 7.0, 0.0), Vector3(16.2 if heavy else 14.7, 10.0 if heavy else 8.0, 0.0),
		Vector2(-6.0 if heavy else -4.5, 28.0 if heavy else 24.0), Vector2(18.5 if heavy else 16.5, 19.5 if heavy else 17.5), item_rest + 1.6, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, -0.35, Vector2(-0.4, 0.15), 1.7, 0.0, 0.25, Vector2(0.15, 0.15))
	var id2 := _make_pose(id_lean - 0.3, 0.55 * w_bias, -0.30, id_lean - 0.2,
		Vector3(-11.8 if heavy else -10.3, 7.5 if heavy else 5.5, 0.0), Vector3(15.8 if heavy else 14.3, 8.5 if heavy else 6.5, 0.0),
		Vector2(-9.5 if heavy else -7.5, 24.5 if heavy else 20.5), Vector2(21.0 if heavy else 19.0, 17.0 if heavy else 15.0), item_rest - 1.2, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, 0.35, Vector2(-0.2, -0.1), 1.1, 0.0, -0.18, Vector2(-0.1, -0.1), 1.0, 0.0, 75.0, 0.52, Vector2.ZERO, true)
	c_idle.add_keyframe(0.0, id0, "cubic_hermite")
	c_idle.add_keyframe(0.42, id1, "cubic_hermite")
	c_idle.add_keyframe(0.78, id2, "cubic_hermite")
	c_idle.add_keyframe(1.0, id0.clone_pose(), "cubic_hermite")
	c_idle.add_contact_window(true, 0.0, 1.0)
	c_idle.add_contact_window(false, 0.0, 1.0)
	lib["idle"] = c_idle

	# ------------------------------------------------------------------ 2. WALK (C¹ cubic_hermite + геометрически согласованный шаг + реальный Heel/Toe перекат!)
	var c_walk := PFPixelPoseClip.new()
	c_walk.clip_name = "walk"
	c_walk.duration = 0.96 if heavy else 0.72
	c_walk.loop = true
	c_walk.animation_fps = 0.0
	c_walk.ease_curve = "cubic_hermite"
	c_walk.reference_speed_px = 34.0 if heavy else 46.0
	# Геометрически согласованный 2-шаговый цикл: 45% stance * 32px = 14.4px << 25.2px досягаемости ног!
	c_walk.stride_length_px = 34.0 if heavy else 32.0
	var wl_lean: float = 7.5 if heavy else 4.5
	var wl_drop: float = 2.4 if heavy else 1.5
	var wl_hip: float = 25.0 if heavy else 27.0
	# Голова стабилизирована по горизонту; Heel (-1.0) -> Flat (0.0) -> Toe (+0.95) перекат стопы!
	var wk0 := _make_pose(wl_lean, 1.0 * w_bias, 0.1, wl_lean,
		Vector3(wl_hip, 8.0, -12.0), Vector3(-wl_hip + 3.0, 12.0, 14.0),
		Vector2(-14.0 if heavy else -12.0, 26.0 if heavy else 22.0), Vector2(20.0, 22.0), item_rest + 4.0,
		1.0, 0.52, 1.0, 0.65, -0.95, 0.85, 0.0, Vector2(0.0, 0.2), 2.8, 0.1, 0.2, Vector2(0.4, 0.0))
	var wk1 := _make_pose(wl_lean + 1.0, wl_drop, 0.45, wl_lean + 0.8,
		Vector3(wl_hip * 0.48, 22.0, 0.0), Vector3(-wl_hip * 0.85, 30.0, 16.0),
		Vector2(-17.0 if heavy else -15.0, 28.0 if heavy else 26.0), Vector2(22.0, 26.0), item_rest + 6.0,
		1.0, 0.0, 1.0, 0.0, -0.10, 0.55, -0.45, Vector2(0.3, 0.6), 3.4, 0.25, 0.3, Vector2(0.6, 0.3))
	var wk2 := _make_pose(wl_lean - 0.5, 0.7 * w_bias, -0.25, wl_lean - 0.4,
		Vector3(-4.0, 10.0, 0.0), Vector3(11.0, 48.0, 8.0),
		Vector2(2.0, 20.0), Vector2(4.0, 20.0), item_rest + 0.5,
		1.0, 0.0, 1.0, 0.0, 0.05, -0.20, 0.2, Vector2(0.1, -0.3), 2.6, 0.05, 0.0, Vector2(0.35, -0.2))
	var wk3 := _make_pose(wl_lean + 0.6, 0.4 * w_bias, -0.50, wl_lean + 0.5,
		Vector3(-wl_hip * 0.74, 12.0, 14.0), Vector3(wl_hip + 2.0, 16.0, -10.0),
		Vector2(14.0, 22.0), Vector2(-10.0, 19.0), item_rest - 3.5,
		0.84, 0.0, 0.88, 0.0, 0.95, -0.60, 0.3, Vector2(0.2, -0.5), 3.0, 0.2, -0.2, Vector2(0.5, -0.2))
	var wk4 := _make_pose(wl_lean, 1.0 * w_bias, 0.1, wl_lean,
		Vector3(-wl_hip + 3.0, 12.0, 14.0), Vector3(wl_hip, 8.0, -12.0),
		Vector2(15.0, 24.0), Vector2(-12.0, 20.0), item_rest - 5.0,
		0.52, 1.0, 0.65, 1.0, 0.85, -0.95, 0.0, Vector2(0.0, 0.2), 2.8, 0.1, -0.2, Vector2(0.4, 0.0))
	var wk5 := _make_pose(wl_lean + 1.0, wl_drop, 0.45, wl_lean + 0.8,
		Vector3(-wl_hip * 0.85, 30.0, 16.0), Vector3(wl_hip * 0.48, 22.0, 0.0),
		Vector2(18.0, 27.0), Vector2(-15.0, 23.0), item_rest - 6.0,
		0.0, 1.0, 0.0, 1.0, 0.55, -0.10, -0.45, Vector2(0.3, 0.6), 3.4, 0.25, -0.3, Vector2(0.6, 0.3))
	var wk6 := _make_pose(wl_lean - 0.5, 0.7 * w_bias, -0.25, wl_lean - 0.4,
		Vector3(11.0, 48.0, 8.0), Vector3(-4.0, 10.0, 0.0),
		Vector2(4.0, 20.0), Vector2(2.0, 20.0), item_rest + 0.5,
		0.0, 1.0, 0.0, 1.0, -0.20, 0.05, 0.2, Vector2(0.1, -0.3), 2.6, 0.05, 0.0, Vector2(0.35, -0.2))
	var wk7 := _make_pose(wl_lean + 0.6, 0.4 * w_bias, -0.50, wl_lean + 0.5,
		Vector3(wl_hip + 2.0, 16.0, -10.0), Vector3(-wl_hip * 0.74, 12.0, 14.0),
		Vector2(-10.0, 19.0), Vector2(14.0, 22.0), item_rest + 3.5,
		0.0, 0.84, 0.0, 0.88, -0.60, 0.95, 0.3, Vector2(0.2, -0.5), 3.0, 0.2, 0.2, Vector2(0.5, -0.2))
	c_walk.add_keyframe(0.0, wk0, "cubic_hermite")
	c_walk.add_keyframe(0.125, wk1, "cubic_hermite")
	c_walk.add_keyframe(0.25, wk2, "cubic_hermite")
	c_walk.add_keyframe(0.375, wk3, "cubic_hermite")
	c_walk.add_keyframe(0.5, wk4, "cubic_hermite")
	c_walk.add_keyframe(0.625, wk5, "cubic_hermite")
	c_walk.add_keyframe(0.75, wk6, "cubic_hermite")
	c_walk.add_keyframe(0.875, wk7, "cubic_hermite")
	c_walk.add_keyframe(1.0, wk0.clone_pose(), "cubic_hermite")
	c_walk.add_contact_window(true, 0.0, 0.44)
	c_walk.add_contact_window(false, 0.50, 0.94)
	c_walk.add_event(0.04, "footstep")
	c_walk.add_event(0.54, "footstep")
	lib["walk"] = c_walk

	# ------------------------------------------------------------------ 3. RUN (C¹ cubic_hermite + геометрически согласованный stride 46px / 42px!)
	var c_run := PFPixelPoseClip.new()
	c_run.clip_name = "run"
	c_run.duration = 0.68 if heavy else 0.54
	c_run.loop = true
	c_run.animation_fps = 0.0
	c_run.ease_curve = "cubic_hermite"
	c_run.reference_speed_px = 62.0 if heavy else 86.0
	# 29% stance * 46px = 13.3px << 27.6px досягаемости ног -> 0 overflow, нулевое скольжение и срывы!
	c_run.stride_length_px = 42.0 if heavy else 46.0
	var rn_lean: float = 11.5 if heavy else 10.5
	var rn_hip: float = 31.0 if heavy else 35.0
	var r0 := _make_pose(rn_lean, 1.8 * w_bias, 0.15, rn_lean,
		Vector3(rn_hip, 16.0, -10.0), Vector3(-rn_hip * 0.78, 36.0, 14.0),
		Vector2(-10.0, 34.0), Vector2(28.0, 44.0), 40.0,
		1.0, 0.0, 1.0, 0.0, -0.85, 0.55, -0.15, Vector2(0.4, 0.2), 6.2, 0.8, 0.35, Vector2(1.6, 0.1))
	var r1 := _make_pose(rn_lean + 1.2, 3.0 if heavy else 2.5, 0.45, rn_lean + 1.0,
		Vector3(14.0, 34.0, 0.0), Vector3(-28.0, 66.0, 14.0),
		Vector2(-3.0, 42.0), Vector2(18.0, 52.0), 44.0,
		1.0, 0.0, 1.0, 0.0, 0.0, 0.0, -0.45, Vector2(0.7, 0.6), 7.2, 1.0, 0.45, Vector2(1.9, 0.3))
	var r2 := _make_pose(rn_lean + 0.5, 1.6, -0.15, rn_lean + 0.4,
		Vector3(-rn_hip * 0.72, 14.0, 16.0), Vector3(rn_hip * 0.72, 68.0, 4.0),
		Vector2(18.0, 44.0), Vector2(-12.0, 36.0), 38.0,
		0.76, 0.0, 0.85, 0.0, 1.0, -0.20, 0.25, Vector2(0.5, -0.2), 6.8, 1.2, 0.0, Vector2(1.7, -0.2))
	var r3 := _make_pose(rn_lean - 0.6, 1.0, -0.50, rn_lean - 0.5,
		Vector3(-rn_hip * 0.86, 42.0, 16.0), Vector3(rn_hip + 2.0, 22.0, -8.0),
		Vector2(26.0, 38.0), Vector2(-20.0, 28.0), 32.0,
		0.0, 0.0, 0.0, 0.0, 0.45, -0.45, 0.4, Vector2(0.2, -0.5), 7.6, 1.6, -0.3, Vector2(2.0, -0.4))
	var r4 := _make_pose(rn_lean, 1.8 * w_bias, 0.15, rn_lean,
		Vector3(-rn_hip * 0.78, 36.0, 14.0), Vector3(rn_hip, 16.0, -10.0),
		Vector2(24.0, 42.0), Vector2(-12.0, 34.0), 30.0,
		0.0, 1.0, 0.0, 1.0, 0.55, -0.85, -0.15, Vector2(0.4, 0.2), 6.2, 0.8, -0.35, Vector2(1.6, 0.1))
	var r5 := _make_pose(rn_lean + 1.2, 3.0 if heavy else 2.5, 0.45, rn_lean + 1.0,
		Vector3(-28.0, 66.0, 14.0), Vector3(14.0, 34.0, 0.0),
		Vector2(15.0, 48.0), Vector2(-5.0, 42.0), 34.0,
		0.0, 1.0, 0.0, 1.0, 0.0, 0.0, -0.45, Vector2(0.7, 0.6), 7.2, 1.0, -0.45, Vector2(1.9, 0.3))
	var r6 := _make_pose(rn_lean + 0.5, 1.6, -0.15, rn_lean + 0.4,
		Vector3(rn_hip * 0.72, 68.0, 4.0), Vector3(-rn_hip * 0.72, 14.0, 16.0),
		Vector2(-8.0, 36.0), Vector2(20.0, 44.0), 42.0,
		0.0, 0.76, 0.0, 0.85, -0.20, 1.0, 0.25, Vector2(0.5, -0.2), 6.8, 1.2, 0.0, Vector2(1.7, -0.2))
	var r7 := _make_pose(rn_lean - 0.6, 1.0, -0.50, rn_lean - 0.5,
		Vector3(rn_hip + 2.0, 22.0, -8.0), Vector3(-rn_hip * 0.86, 42.0, 16.0),
		Vector2(-16.0, 30.0), Vector2(28.0, 40.0), 45.0,
		0.0, 0.0, 0.0, 0.0, -0.45, 0.45, 0.4, Vector2(0.2, -0.5), 7.6, 1.6, 0.3, Vector2(2.0, -0.4))
	c_run.add_keyframe(0.0, r0, "cubic_hermite")
	c_run.add_keyframe(0.125, r1, "cubic_hermite")
	c_run.add_keyframe(0.25, r2, "cubic_hermite")
	c_run.add_keyframe(0.375, r3, "cubic_hermite")
	c_run.add_keyframe(0.5, r4, "cubic_hermite")
	c_run.add_keyframe(0.625, r5, "cubic_hermite")
	c_run.add_keyframe(0.75, r6, "cubic_hermite")
	c_run.add_keyframe(0.875, r7, "cubic_hermite")
	c_run.add_keyframe(1.0, r0.clone_pose(), "cubic_hermite")
	c_run.add_contact_window(true, 0.0, 0.25)
	c_run.add_contact_window(false, 0.50, 0.75)
	c_run.add_event(0.03, "footstep")
	c_run.add_event(0.53, "footstep")
	lib["run"] = c_run

	# ------------------------------------------------------------------ 4. START WALK & 5. START RUN
	var c_sw := PFPixelPoseClip.new()
	c_sw.clip_name = "start_walk"
	c_sw.duration = 0.22
	c_sw.loop = false
	c_sw.animation_fps = 0.0
	var sw0 := _make_pose(7.0, 1.2 * w_bias, 0.2, 6.5,
		Vector3(-15.0, 13.0, 4.0), Vector3(19.0, 20.0, 0.0),
		Vector2(-10.0, 24.0), Vector2(22.0, 22.0), item_rest + 5.0, 1.0, 0.45, 1.0, 0.45,
		0.3, -0.2, -0.3, Vector2(0.8, 0.3), 2.6, 0.2, 0.2, Vector2(0.8, 0.1))
	c_sw.add_keyframe(0.0, id0.clone_pose(), "ease_in_out")
	c_sw.add_keyframe(0.45, sw0, "ease_out")
	c_sw.add_keyframe(1.0, wk0.clone_pose())
	lib["start_walk"] = c_sw

	var c_sr := PFPixelPoseClip.new()
	c_sr.clip_name = "start_run"
	c_sr.duration = 0.20
	c_sr.loop = false
	c_sr.animation_fps = 0.0
	var sr0 := _make_pose(14.0, 2.6, 0.4, 13.0,
		Vector3(-26.0, 28.0, 12.0), Vector3(28.0, 42.0, 0.0),
		Vector2(-16.0, 42.0), Vector2(30.0, 50.0), 46.0, 1.0, 0.0, 1.0, 0.0,
		0.7, -0.3, -0.6, Vector2(1.2, 0.7), 6.2, 0.8, 0.3, Vector2(1.8, 0.2))
	c_sr.add_keyframe(0.0, sr0, "ease_out")
	c_sr.add_keyframe(1.0, r0.clone_pose())
	lib["start_run"] = c_sr

	# ------------------------------------------------------------------ 6. STOP (мягкое естественное торможение без откидывания головы!)
	var c_stop := PFPixelPoseClip.new()
	c_stop.clip_name = "stop"
	c_stop.duration = 0.32 if heavy else 0.24
	c_stop.loop = false
	c_stop.animation_fps = 0.0
	var stp0 := _make_pose(-3.5, 2.0 * w_bias, 0.4, -2.5,
		Vector3(24.0, 16.0, -8.0), Vector3(-18.0, 18.0, 5.0),
		Vector2(18.0, 20.0), Vector2(-12.0, 26.0), item_rest - 10.0, 1.0, 1.0, 1.0, 1.0,
		-0.7, 0.3, -0.4, Vector2(-0.8, 0.5), -0.5, 0.4, -0.4, Vector2(-1.2, 0.2))
	var stp1 := _make_pose(3.2, 1.0, 0.1, 3.0,
		Vector3(-10.0, 8.0, 0.0), Vector3(16.0, 9.0, 0.0),
		Vector2(-8.0, 23.0), Vector2(20.0, 18.0), item_rest + 2.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, 0.1, Vector2(0.2, 0.1), 2.2, 0.0, 0.2, Vector2(0.4, 0.0))
	c_stop.add_keyframe(0.0, stp0, "ease_out", 0.14)
	c_stop.add_keyframe(0.58, stp1, "ease_in_out")
	c_stop.add_keyframe(1.0, id0.clone_pose())
	c_stop.add_contact_window(true, 0.0, 1.0)
	c_stop.add_contact_window(false, 0.0, 1.0)
	c_stop.add_event(0.05, "skid_dust")
	lib["stop"] = c_stop

	# ------------------------------------------------------------------ 7. TURN (плавный разворот с хлёстом плаща)
	var c_turn := PFPixelPoseClip.new()
	c_turn.clip_name = "turn"
	c_turn.duration = 0.22 if heavy else 0.16
	c_turn.loop = false
	c_turn.animation_fps = 0.0
	var tr0 := _make_pose(-3.0, 1.8, 0.3, -2.0,
		Vector3(12.0, 22.0, 0.0), Vector3(-14.0, 20.0, 6.0),
		Vector2(22.0, 34.0), Vector2(-8.0, 30.0), item_rest - 14.0, 1.0, 0.55, 1.0, 0.55,
		0.2, 0.4, -0.35, Vector2(-0.6, 0.4), 7.5, 1.0, 0.6, Vector2(-1.6, 0.0), 0.75)
	c_turn.add_keyframe(0.0, tr0, "ease_out", 0.12)
	c_turn.add_keyframe(1.0, id0.clone_pose())
	lib["turn"] = c_turn

	# ------------------------------------------------------------------ 8. CROUCH
	var c_crouch := PFPixelPoseClip.new()
	c_crouch.clip_name = "crouch"
	c_crouch.duration = 2.0
	c_crouch.loop = true
	c_crouch.animation_fps = 0.0
	var cr0 := _make_pose(12.0, 5.8, 0.3, 10.0,
		Vector3(32.0, 68.0, 0.0), Vector3(-22.0, 60.0, 12.0),
		Vector2(-8.0, 38.0), Vector2(32.0, 42.0), 18.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.4, -0.7, Vector2(-0.4, 0.3), 3.2, 0.0, 0.15, Vector2(0.4, 0.2))
	var cr1 := cr0.clone_pose()
	cr1.bob = 0.65
	cr1.crouch = 6.15
	c_crouch.add_keyframe(0.0, cr0, "ease_in_out")
	c_crouch.add_keyframe(0.5, cr1, "ease_in_out")
	c_crouch.add_keyframe(1.0, cr0.clone_pose())
	c_crouch.add_contact_window(true, 0.0, 1.0)
	c_crouch.add_contact_window(false, 0.0, 1.0)
	lib["crouch"] = c_crouch

	# ------------------------------------------------------------------ 9-13. JUMP (Anticipation / Takeoff / Rise / Apex / Fall)
	var c_ja := PFPixelPoseClip.new()
	c_ja.clip_name = "jump_anticipation"
	c_ja.duration = 0.10 if heavy else 0.06
	c_ja.loop = false
	c_ja.animation_fps = 0.0
	var ja0 := _make_pose(12.0, 4.6, 0.8, 10.0,
		Vector3(22.0, 54.0, 0.0), Vector3(-16.0, 48.0, 8.0),
		Vector2(-24.0, 32.0), Vector2(-14.0, 36.0), 14.0, 1.0, 1.0, 1.0, 1.0,
		0.25, 0.25, -0.9, Vector2(0.0, 1.0), 4.0, -0.4, 0.0, Vector2(0.7, 0.7), 0.65)
	c_ja.add_keyframe(0.0, ja0, "ease_in")
	c_ja.add_keyframe(1.0, ja0.clone_pose())
	lib["jump_anticipation"] = c_ja

	var c_jt := PFPixelPoseClip.new()
	c_jt.clip_name = "jump_takeoff"
	c_jt.duration = 0.12
	c_jt.loop = false
	c_jt.animation_fps = 0.0
	var jt0 := _make_pose(4.0, -1.4, -0.9, 14.0,
		Vector3(-12.0, 10.0, 24.0), Vector3(30.0, 46.0, 14.0),
		Vector2(34.0, 46.0), Vector2(64.0, 36.0), 48.0, 0.0, 0.0, 0.0, 0.0,
		0.9, 0.2, 0.8, Vector2(0.3, -1.1), 2.6, -2.8, 0.0, Vector2(0.6, 1.6), 0.75)
	c_jt.add_keyframe(0.0, jt0, "ease_out")
	c_jt.add_keyframe(1.0, jt0.clone_pose())
	lib["jump_takeoff"] = c_jt

	var c_jr := PFPixelPoseClip.new()
	c_jr.clip_name = "jump_rise"
	c_jr.duration = 0.26
	c_jr.loop = false
	c_jr.animation_fps = 0.0
	var jr0 := _make_pose(7.0, -0.8, -0.6, 14.0,
		Vector3(34.0, 68.0, 14.0), Vector3(-18.0, 28.0, 20.0),
		Vector2(24.0, 44.0), Vector2(52.0, 40.0), 40.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.55, Vector2(0.0, -0.6), 4.0, -2.6, 0.15, Vector2(1.0, 1.5), 0.85)
	var jr1 := _make_pose(5.0, -0.3, -0.3, 8.0,
		Vector3(26.0, 60.0, 10.0), Vector3(-12.0, 34.0, 14.0),
		Vector2(28.0, 38.0), Vector2(60.0, 34.0), 36.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.35, Vector2(0.0, -0.3), 4.5, -0.8, 0.2, Vector2(0.9, 0.7), 0.9)
	c_jr.add_keyframe(0.0, jr0, "ease_out")
	c_jr.add_keyframe(1.0, jr1)
	lib["jump_rise"] = c_jr

	var c_jp := PFPixelPoseClip.new()
	c_jp.clip_name = "jump_apex"
	c_jp.duration = 0.18
	c_jp.loop = false
	c_jp.animation_fps = 0.0
	var jp0 := _make_pose(4.0, 0.2, -0.1, 2.0,
		Vector3(20.0, 52.0, 4.0), Vector3(-10.0, 44.0, 6.0),
		Vector2(34.0, 30.0), Vector2(72.0, 24.0), 28.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.25, Vector2.ZERO, 5.2, 1.4, 0.35, Vector2(0.9, -0.3), 1.0)
	c_jp.add_keyframe(0.0, jp0, "ease_in_out")
	c_jp.add_keyframe(1.0, jp0.clone_pose())
	lib["jump_apex"] = c_jp

	var c_fl := PFPixelPoseClip.new()
	c_fl.clip_name = "fall"
	c_fl.duration = 0.32
	c_fl.loop = true
	c_fl.animation_fps = 0.0
	var fl0 := _make_pose(5.0, 0.8, 0.3, -10.0,
		Vector3(16.0, 30.0, -6.0), Vector3(-10.0, 50.0, -4.0),
		Vector2(42.0, 22.0), Vector2(92.0, 18.0), 18.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.7, Vector2(0.0, 0.1), 5.6, 5.2, 0.4, Vector2(1.0, -2.0), 1.0)
	var fl1 := fl0.clone_pose()
	fl1.arm_far.x = 98.0
	fl1.cloth_lift = 6.0
	fl1.cloth_sway = -0.4
	c_fl.add_keyframe(0.0, fl0, "ease_in_out")
	c_fl.add_keyframe(0.5, fl1, "ease_in_out")
	c_fl.add_keyframe(1.0, fl0.clone_pose())
	lib["fall"] = c_fl

	# ------------------------------------------------------------------ 14-15. SOFT & HEAVY LANDING
	var c_sl := PFPixelPoseClip.new()
	c_sl.clip_name = "soft_landing"
	c_sl.duration = 0.22
	c_sl.loop = false
	c_sl.animation_fps = 0.0
	var sl0 := _make_pose(8.0, 3.2, 0.6, 6.0,
		Vector3(18.0, 40.0, 0.0), Vector3(-16.0, 36.0, 4.0),
		Vector2(-10.0, 32.0), Vector2(26.0, 34.0), 24.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, -0.7, Vector2(0.0, 0.6), 5.0, 1.4, 0.0, Vector2(0.6, 0.9), 0.85)
	c_sl.add_keyframe(0.0, sl0, "ease_out", 0.16)
	c_sl.add_keyframe(1.0, id0.clone_pose())
	c_sl.add_contact_window(true, 0.0, 1.0)
	c_sl.add_contact_window(false, 0.0, 1.0)
	lib["soft_landing"] = c_sl

	var c_hl := PFPixelPoseClip.new()
	c_hl.clip_name = "heavy_landing"
	c_hl.duration = 0.36
	c_hl.loop = false
	c_hl.animation_fps = 16.0
	var hl0 := _make_pose(16.0, 6.0, 1.2, 2.0,
		Vector3(30.0, 72.0, 0.0), Vector3(-24.0, 66.0, 10.0),
		Vector2(-20.0, 42.0), Vector2(38.0, 48.0), 12.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.3, -1.4, Vector2(0.4, 1.4), 7.2, 2.4, 0.0, Vector2(1.0, 1.6), 0.75)
	c_hl.add_keyframe(0.0, hl0, "ease_out", 0.35)
	c_hl.add_keyframe(0.68, sl0.clone_pose(), "ease_in_out")
	c_hl.add_keyframe(1.0, id0.clone_pose())
	c_hl.add_contact_window(true, 0.0, 1.0)
	c_hl.add_contact_window(false, 0.0, 1.0)
	c_hl.add_event(0.02, "heavy_land")
	lib["heavy_landing"] = c_hl

	# ------------------------------------------------------------------ 16-17. DASH & DASH RECOVERY
	var c_dsh := PFPixelPoseClip.new()
	c_dsh.clip_name = "dash"
	c_dsh.duration = 0.16
	c_dsh.loop = false
	c_dsh.animation_fps = 24.0
	c_dsh.allowed_ik_near = false
	c_dsh.allowed_ik_far = false
	var d0 := _make_pose(24.0, 4.2, 0.8, 18.0,
		Vector3(40.0, 60.0, 10.0), Vector3(-40.0, 28.0, 20.0),
		Vector2(-26.0, 22.0), Vector2(58.0, 42.0), 12.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, -0.8, Vector2(1.6, 0.3), 14.0, 3.0, 0.0, Vector2(3.6, -0.3), 0.4, 0.0, 75.0, 1.15)
	c_dsh.add_keyframe(0.0, d0, "stepped")
	c_dsh.add_keyframe(1.0, d0.clone_pose())
	lib["dash"] = c_dsh

	var c_dr := PFPixelPoseClip.new()
	c_dr.clip_name = "dash_recovery"
	c_dr.duration = 0.20
	c_dr.loop = false
	c_dr.animation_fps = 0.0
	c_dr.add_keyframe(0.0, stp0.clone_pose(), "ease_out", 0.12)
	c_dr.add_keyframe(1.0, id0.clone_pose())
	c_dr.add_contact_window(true, 0.0, 1.0)
	c_dr.add_contact_window(false, 0.0, 1.0)
	lib["dash_recovery"] = c_dr

	# ------------------------------------------------------------------ 18-21. ATTACKS (выразительный замах -> резкий контакт -> вынос!)
	var a_wind := _make_pose(-13.0 if agile else -18.0, 2.0 * w_bias, 0.4, -6.0,
		Vector3(-16.0, 16.0, 0.0), Vector3(24.0, 18.0, 0.0),
		Vector2(154.0 if agile else 166.0, 40.0), Vector2(52.0, 60.0),
		212.0 if agile else 228.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 1.0, Vector2(-1.2, 0.3),
		-2.4, 0.4, -0.4, Vector2(-1.4, 0.1), 0.4, 0.0, 75.0, 0.82)
	var a_hit := _make_pose(18.0 if agile else 22.0, 3.0 * w_bias, 0.6, 12.0,
		Vector3(28.0, 22.0, 0.0), Vector3(-24.0, 14.0, 8.0),
		Vector2(74.0, 6.0), Vector2(-24.0, 28.0),
		72.0, 1.0, 0.78, 1.0, 0.78, 0.0, 0.7, -0.6, Vector2(2.0, 0.4),
		10.0, 1.8, 0.6, Vector2(2.6, 0.3), 0.3, 1.0, 102.0 if agile else 118.0, 1.15, Vector2(2.4, 0.0))
	var a_follow := _make_pose(13.0, 1.8 * w_bias, 0.3, 9.0,
		Vector3(22.0, 18.0, 0.0), Vector3(-18.0, 12.0, 5.0),
		Vector2(40.0, 18.0), Vector2(-14.0, 24.0),
		34.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.25, -0.3, Vector2(1.0, 0.1),
		5.8, 0.8, 0.3, Vector2(1.4, 0.1), 0.65, 0.28, 56.0, 0.80, Vector2(1.4, 0.0))

	var c_aa := PFPixelPoseClip.new()
	c_aa.clip_name = "attack_anticipation"
	c_aa.duration = 0.48 if heavy else 0.14
	c_aa.loop = false
	c_aa.animation_fps = fps_action
	c_aa.add_keyframe(0.0, id0.clone_pose(), "ease_out")
	c_aa.add_keyframe(0.65, a_wind, "stepped", 0.85)
	c_aa.add_keyframe(1.0, a_wind.clone_pose())
	c_aa.add_contact_window(true, 0.0, 1.0)
	c_aa.add_contact_window(false, 0.0, 1.0)
	lib["attack_anticipation"] = c_aa

	var c_act := PFPixelPoseClip.new()
	c_act.clip_name = "attack_action"
	c_act.duration = 0.26 if heavy else 0.16
	c_act.loop = false
	c_act.animation_fps = 24.0
	c_act.add_keyframe(0.0, a_wind.clone_pose(), "stepped")
	c_act.add_keyframe(0.22, a_hit, "ease_out", 0.35)
	c_act.add_keyframe(1.0, a_follow)
	c_act.add_event(0.24, "strike_hit")
	lib["attack_action"] = c_act

	var c_ar := PFPixelPoseClip.new()
	c_ar.clip_name = "attack_recovery"
	c_ar.duration = 0.56 if heavy else 0.24
	c_ar.loop = false
	c_ar.animation_fps = 0.0
	c_ar.add_keyframe(0.0, a_follow.clone_pose(), "ease_in_out", 0.28 if heavy else 0.12)
	c_ar.add_keyframe(1.0, id0.clone_pose())
	c_ar.add_contact_window(true, 0.0, 1.0)
	c_ar.add_contact_window(false, 0.0, 1.0)
	lib["attack_recovery"] = c_ar

	var c_str := PFPixelPoseClip.new()
	c_str.clip_name = "strike"
	c_str.duration = 0.52 if heavy else 0.36
	c_str.loop = false
	c_str.animation_fps = 24.0
	c_str.add_keyframe(0.0, id0.clone_pose(), "ease_in")
	c_str.add_keyframe(0.20, a_wind.clone_pose(), "stepped", 0.60)
	c_str.add_keyframe(0.32, a_hit.clone_pose(), "ease_out", 0.32, {"arms": "stepped", "item": "stepped"})
	c_str.add_keyframe(0.64, a_follow.clone_pose(), "ease_in_out", 0.14)
	c_str.add_keyframe(1.0, id0.clone_pose())
	c_str.add_event(0.31, "strike_hit")
	lib["strike"] = c_str

	var c_str_air := c_str.duplicate(true) as PFPixelPoseClip
	c_str_air.clip_name = "strike_air"
	c_str_air.allowed_ik_near = false
	c_str_air.allowed_ik_far = false
	lib["strike_air"] = c_str_air

	# ------------------------------------------------------------------ 22-25. HURT, STAGGER, DEATH, INTERACTION
	var h_pose := _make_pose(-16.0, 2.2, 0.6, 8.0,
		Vector3(-10.0, 18.0, 0.0), Vector3(16.0, 16.0, -6.0),
		Vector2(-26.0, 42.0), Vector2(-12.0, 36.0), -10.0, 1.0, 0.65, 1.0, 0.65,
		0.0, -0.4, 1.0, Vector2(-1.6, 0.3), -2.5, 1.2, -0.6, Vector2(-2.0, 0.4), 0.55)
	var c_hurt := PFPixelPoseClip.new()
	c_hurt.clip_name = "hurt"
	c_hurt.duration = 0.24
	c_hurt.loop = false
	c_hurt.animation_fps = 20.0
	c_hurt.add_keyframe(0.0, h_pose, "ease_out", 0.28)
	c_hurt.add_keyframe(1.0, id0.clone_pose())
	lib["hurt"] = c_hurt

	var c_stag := PFPixelPoseClip.new()
	c_stag.clip_name = "stagger"
	c_stag.duration = 0.34 if heavy else 0.26
	c_stag.loop = false
	c_stag.animation_fps = 16.0
	var stg1 := h_pose.clone_pose()
	stg1.lean_deg = -10.0
	stg1.crouch = 3.2
	stg1.leg_near = Vector3(-20.0, 28.0, 4.0)
	c_stag.add_keyframe(0.0, h_pose.clone_pose(), "ease_out", 0.24)
	c_stag.add_keyframe(0.55, stg1, "ease_in_out")
	c_stag.add_keyframe(1.0, id0.clone_pose())
	lib["stagger"] = c_stag

	var c_death := PFPixelPoseClip.new()
	c_death.clip_name = "death"
	c_death.duration = 0.60 if heavy else 0.48
	c_death.loop = false
	c_death.animation_fps = 16.0
	c_death.allowed_ik_near = false
	c_death.allowed_ik_far = false
	var d_mid := _make_pose(14.0, 7.2, 1.0, -10.0,
		Vector3(36.0, 86.0, 0.0), Vector3(-16.0, 78.0, 10.0),
		Vector2(20.0, 26.0), Vector2(36.0, 22.0), 62.0, 1.0, 1.0, 0.6, 0.6,
		0.0, 0.0, -1.4, Vector2(0.4, 1.0), 3.6, 0.4, 0.0, Vector2(0.7, 1.0), 0.5)
	var d_end := _make_pose(30.0, 11.0, 1.4, -22.0,
		Vector3(52.0, 110.0, 0.0), Vector3(-20.0, 94.0, 12.0),
		Vector2(36.0, 16.0), Vector2(52.0, 20.0), 82.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, -1.8, Vector2(1.0, 1.4), 2.2, 0.0, 0.0, Vector2(0.8, 1.4), 0.3)
	c_death.add_keyframe(0.0, h_pose.clone_pose(), "ease_in")
	c_death.add_keyframe(0.45, d_mid, "ease_out", 0.22)
	c_death.add_keyframe(1.0, d_end)
	lib["death"] = c_death

	var c_int := PFPixelPoseClip.new()
	c_int.clip_name = "interaction"
	c_int.duration = 0.46
	c_int.loop = false
	c_int.animation_fps = 0.0
	var in0 := _make_pose(7.0, 1.0, -0.2, 7.0,
		Vector3(-10.0, 9.0, 0.0), Vector3(16.0, 10.0, 0.0),
		Vector2(76.0, 24.0), Vector2(44.0, 28.0), 74.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, 0.35, Vector2(0.7, 0.0), 2.2, 0.0, 0.15, Vector2(0.3, -0.1), 0.9, 0.0, 75.0, 1.05)
	c_int.add_keyframe(0.0, id0.clone_pose(), "ease_out")
	c_int.add_keyframe(0.42, in0, "ease_in_out", 0.30)
	c_int.add_keyframe(1.0, id0.clone_pose())
	c_int.add_event(0.42, "interact_trigger")
	lib["interaction"] = c_int

	# ------------------------------------------------------------------ АДДИТИВНЫЕ КЛИПЫ
	var ref_z := PFPixelPose.new()
	ref_z.arm_near = Vector2.ZERO
	ref_z.arm_far = Vector2.ZERO
	ref_z.leg_near = Vector3.ZERO
	ref_z.leg_far = Vector3.ZERO
	ref_z.item_angle_deg = 0.0
	ref_z.accent_glow = 0.0

	var c_ab := PFPixelPoseClip.new()
	c_ab.clip_name = "add_breath"
	c_ab.duration = 2.8
	c_ab.loop = true
	c_ab.is_additive = true
	c_ab.reference_pose = ref_z
	var ab0 := ref_z.clone_pose()
	var ab1 := ref_z.clone_pose()
	ab1.bob = 0.35
	ab1.shoulder_shrug = -0.30
	ab1.lean_deg = 0.5
	var ab2 := ref_z.clone_pose()
	ab2.bob = -0.30
	ab2.shoulder_shrug = 0.30
	ab2.lean_deg = -0.3
	c_ab.add_keyframe(0.0, ab0, "ease_in_out")
	c_ab.add_keyframe(0.45, ab1, "ease_in_out")
	c_ab.add_keyframe(0.82, ab2, "ease_in_out")
	c_ab.add_keyframe(1.0, ab0.clone_pose())
	lib["add_breath"] = c_ab

	var c_al := PFPixelPoseClip.new()
	c_al.clip_name = "add_land_impact"
	c_al.duration = 0.24
	c_al.loop = false
	c_al.is_additive = true
	c_al.reference_pose = ref_z
	var al1 := ref_z.clone_pose()
	al1.crouch = 2.4
	al1.bob = 0.7
	al1.lean_deg = 4.0
	al1.shoulder_shrug = -0.8
	al1.head_deg = 2.0
	al1.arm_near = Vector2(-6.0, 9.0)
	c_al.add_keyframe(0.0, al1, "ease_out", 0.16)
	c_al.add_keyframe(1.0, ref_z.clone_pose())
	lib["add_land_impact"] = c_al

	var c_ah := PFPixelPoseClip.new()
	c_ah.clip_name = "add_hurt_flinch"
	c_ah.duration = 0.22
	c_ah.loop = false
	c_ah.is_additive = true
	c_ah.reference_pose = ref_z
	var ah1 := ref_z.clone_pose()
	ah1.lean_deg = -10.0
	ah1.head_deg = 8.0
	ah1.shoulder_shrug = 0.9
	ah1.arm_near = Vector2(-14.0, 12.0)
	ah1.arm_far = Vector2(-10.0, 10.0)
	c_ah.add_keyframe(0.0, ah1, "ease_out", 0.20)
	c_ah.add_keyframe(1.0, ref_z.clone_pose())
	lib["add_hurt_flinch"] = c_ah

	var c_at := PFPixelPoseClip.new()
	c_at.clip_name = "add_turn_lean"
	c_at.duration = 0.20
	c_at.loop = false
	c_at.is_additive = true
	c_at.reference_pose = ref_z
	var at1 := ref_z.clone_pose()
	at1.lean_deg = -4.5
	at1.head_deg = -3.0
	at1.cloth_flare = 4.5
	c_at.add_keyframe(0.0, at1, "ease_out")
	c_at.add_keyframe(1.0, ref_z.clone_pose())
	lib["add_turn_lean"] = c_at

	return lib
