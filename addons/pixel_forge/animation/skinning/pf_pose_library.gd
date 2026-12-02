@tool
class_name PFPoseLibrary
extends RefCounted
## Художественная библиотека ключевых поз и клипов Pixel Forge v3 (25 авторских клипов + аддитивные слои):
## - Индивидуально поставленные ключевые позы по классическим принципам анимации
##   (Anticipation, Squash & Stretch, Follow Through, Overlapping Action, Weight, Appeal);
## - Явные контактные окна стоп (contact_windows_near/far) и длина шага (stride_length_px);
## - Различающиеся стили характера движения:
##   * "agile_tuner"    — лёгкий, резкий, 16 FPS акценты (ориентир Dead Cells / Katana ZERO);
##   * "heavy_watchman" — тяжёлый, массивный, 12 FPS удержания и мощный замах (ориентир Blasphemous);
##   * "balanced"       — пластичная естественная локомоция (ориентир Prince of Persia / Eastward).

static var _cache: Dictionary = {}  # style -> { clip_name -> PFPixelPoseClip }


static func get_clip_names() -> Array[String]:
	return [
		"idle", "walk", "run", "start_walk", "start_run", "stop", "turn", "crouch",
		"jump_anticipation", "jump_takeoff", "jump_rise", "jump_apex", "fall",
		"soft_landing", "heavy_landing", "dash", "dash_recovery",
		"attack_anticipation", "attack_action", "attack_recovery", "strike",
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
	c_flare: float = 1.5, c_lift: float = 0.0, c_sway: float = 0.0,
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
	var fps_loco: float = 12.0 if heavy else (16.0 if agile else 20.0)
	var fps_action: float = 12.0 if heavy else (20.0 if agile else 16.0)
	var w_bias: float = 1.35 if heavy else (0.90 if agile else 1.0)
	var item_rest: float = 22.0 if heavy else 34.0

	var lib: Dictionary = {}

	# ------------------------------------------------------------------ 1. IDLE (живое дыхание, перенос веса, нахлёст рук)
	var c_idle := PFPixelPoseClip.new()
	c_idle.clip_name = "idle"
	c_idle.duration = 2.6 if heavy else 2.2
	c_idle.loop = true
	c_idle.animation_fps = 12.0
	c_idle.ease_curve = "ease_in_out"
	var id0 := _make_pose(2.0 if agile else 4.0, 0.6 * w_bias, 0.0, 0.0,
		Vector3(-12.0, 7.0, 0.0), Vector3(16.0, 8.0, 0.0),
		Vector2(-7.0, 24.0), Vector2(21.0, 18.0), item_rest, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, 0.0, Vector2(-0.4, 0.0), 1.4, 0.0, 0.2, Vector2(0.0, 0.0))
	var id1 := _make_pose(3.4 if agile else 5.5, 1.1 * w_bias, 0.7, -1.5,
		Vector3(-12.5, 9.0, 0.0), Vector3(16.5, 10.0, 0.0),
		Vector2(-4.0, 28.0), Vector2(18.0, 20.0), item_rest + 3.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, -0.6, Vector2(-0.6, 0.3), 2.2, 0.0, 0.5, Vector2(0.3, 0.4))
	var id2 := _make_pose(1.6 if agile else 3.2, 0.3 * w_bias, -0.65, 1.2,
		Vector3(-11.5, 5.5, 0.0), Vector3(15.5, 6.5, 0.0),
		Vector2(-10.0, 21.0), Vector2(23.0, 16.0), item_rest - 2.5, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, 0.65, Vector2(-0.2, -0.2), 1.0, 0.0, -0.35, Vector2(-0.2, -0.3), 1.0, 0.0, 75.0, 0.60, Vector2.ZERO, true)
	c_idle.add_keyframe(0.0, id0, "ease_in_out", 0.15)
	c_idle.add_keyframe(0.38, id1, "ease_in_out", 0.12)
	c_idle.add_keyframe(0.76, id2, "ease_in_out", 0.10)
	c_idle.add_keyframe(1.0, id0.clone_pose())
	c_idle.add_contact_window(true, 0.0, 1.0)
	c_idle.add_contact_window(false, 0.0, 1.0)
	lib["idle"] = c_idle

	# ------------------------------------------------------------------ 2. WALK (классический 8-фазный цикл: Contact/Down/Passing/Up!)
	var c_walk := PFPixelPoseClip.new()
	c_walk.clip_name = "walk"
	c_walk.duration = 0.92 if heavy else 0.72
	c_walk.loop = true
	c_walk.animation_fps = fps_loco
	c_walk.ease_curve = "ease_in_out"
	c_walk.reference_speed_px = 38.0 if heavy else 48.0
	c_walk.stride_length_px = 34.0 if heavy else 32.0
	var wl_lean: float = 8.0 if heavy else 6.0
	var wl_drop: float = 2.8 if heavy else 1.7
	var wl_hip: float = 25.0 if heavy else 29.0
	# 0.00 Contact (Near heel forward, Far toe push behind)
	var wk0 := _make_pose(wl_lean, 1.0, 0.2, -2.0,
		Vector3(wl_hip, 6.0, -14.0), Vector3(-wl_hip + 4.0, 12.0, 16.0),
		Vector2(-18.0, 24.0), Vector2(24.0, 26.0), item_rest + 6.0,
		1.0, 0.65, 1.0, 0.75, -0.8, 0.9, 0.0, Vector2(0.0, 0.4), 3.6, 0.2, 0.4, Vector2(0.8, 0.0))
	# 0.125 Down (Weight settles onto Near leg, knee cushions, torso drops!)
	var wk1 := _make_pose(wl_lean + 2.5, wl_drop, 0.85, -3.5,
		Vector3(wl_hip * 0.52, 24.0, 0.0), Vector3(-wl_hip * 0.9, 32.0, 22.0),
		Vector2(-24.0, 30.0), Vector2(30.0, 32.0), item_rest + 10.0,
		1.0, 0.0, 1.0, 0.0, 0.0, 0.6, -0.8, Vector2(0.6, 1.1), 4.6, 0.5, 0.6, Vector2(1.1, 0.6))
	# 0.25 Passing (Near supports straight under pelvis, Far knee folds past!)
	var wk2 := _make_pose(wl_lean - 1.0, 0.4, -0.5, 1.0,
		Vector3(-4.0, 8.0, 0.0), Vector3(12.0, 58.0, 10.0),
		Vector2(2.0, 22.0), Vector2(4.0, 24.0), item_rest + 1.0,
		1.0, 0.0, 1.0, 0.0, 0.2, -0.3, 0.4, Vector2(0.2, -0.6), 3.2, 0.1, 0.0, Vector2(0.6, -0.4))
	# 0.375 Up (Push-off on Near toe, highest pelvis, Far extends forward!)
	var wk3 := _make_pose(wl_lean + 1.5, -0.3, -1.0, 2.0,
		Vector3(-wl_hip * 0.78, 10.0, 16.0), Vector3(wl_hip + 4.0, 18.0, -10.0),
		Vector2(20.0, 26.0), Vector2(-14.0, 22.0), item_rest - 5.0,
		0.85, 0.0, 0.9, 0.0, 1.0, -0.6, 0.6, Vector2(0.4, -1.0), 4.0, 0.4, -0.4, Vector2(0.9, -0.5))
	# 0.50 Contact (Far heel forward, Near toe behind)
	var wk4 := _make_pose(wl_lean, 1.0, 0.2, -2.0,
		Vector3(-wl_hip + 4.0, 12.0, 16.0), Vector3(wl_hip, 6.0, -14.0),
		Vector2(22.0, 28.0), Vector2(-18.0, 22.0), item_rest - 8.0,
		0.65, 1.0, 0.75, 1.0, 0.9, -0.8, 0.0, Vector2(0.0, 0.4), 3.6, 0.2, -0.4, Vector2(0.8, 0.0))
	# 0.625 Down (Weight settles onto Far leg)
	var wk5 := _make_pose(wl_lean + 2.5, wl_drop, 0.85, -3.5,
		Vector3(-wl_hip * 0.9, 32.0, 22.0), Vector3(wl_hip * 0.52, 24.0, 0.0),
		Vector2(26.0, 34.0), Vector2(-24.0, 26.0), item_rest - 10.0,
		0.0, 1.0, 0.0, 1.0, 0.6, 0.0, -0.8, Vector2(0.6, 1.1), 4.6, 0.5, -0.6, Vector2(1.1, 0.6))
	# 0.75 Passing (Far supports, Near folds past)
	var wk6 := _make_pose(wl_lean - 1.0, 0.4, -0.5, 1.0,
		Vector3(12.0, 58.0, 10.0), Vector3(-4.0, 8.0, 0.0),
		Vector2(4.0, 22.0), Vector2(2.0, 24.0), item_rest + 1.0,
		0.0, 1.0, 0.0, 1.0, -0.3, 0.2, 0.4, Vector2(0.2, -0.6), 3.2, 0.1, 0.0, Vector2(0.6, -0.4))
	# 0.875 Up (Push-off on Far toe, Near reaches forward)
	var wk7 := _make_pose(wl_lean + 1.5, -0.3, -1.0, 2.0,
		Vector3(wl_hip + 4.0, 18.0, -10.0), Vector3(-wl_hip * 0.78, 10.0, 16.0),
		Vector2(-14.0, 22.0), Vector2(20.0, 26.0), item_rest + 5.0,
		0.0, 0.85, 0.0, 0.9, -0.6, 1.0, 0.6, Vector2(0.4, -1.0), 4.0, 0.4, 0.4, Vector2(0.9, -0.5))
	var wk_hold: float = 0.22 if heavy else 0.08
	c_walk.add_keyframe(0.0, wk0, "ease_in", wk_hold)
	c_walk.add_keyframe(0.125, wk1, "ease_out", wk_hold * 0.8)
	c_walk.add_keyframe(0.25, wk2, "ease_in_out", 0.0)
	c_walk.add_keyframe(0.375, wk3, "ease_in", 0.0)
	c_walk.add_keyframe(0.5, wk4, "ease_in", wk_hold)
	c_walk.add_keyframe(0.625, wk5, "ease_out", wk_hold * 0.8)
	c_walk.add_keyframe(0.75, wk6, "ease_in_out", 0.0)
	c_walk.add_keyframe(0.875, wk7, "ease_in", 0.0)
	c_walk.add_keyframe(1.0, wk0.clone_pose())
	c_walk.add_contact_window(true, 0.0, 0.44)
	c_walk.add_contact_window(false, 0.50, 0.94)
	c_walk.add_event(0.04, "footstep")
	c_walk.add_event(0.54, "footstep")
	lib["walk"] = c_walk

	# ------------------------------------------------------------------ 3. RUN (8-фазный спортивный бег: Contact/Compression/Passing/Flight!)
	var c_run := PFPixelPoseClip.new()
	c_run.clip_name = "run"
	c_run.duration = 0.68 if heavy else 0.52
	c_run.loop = true
	c_run.animation_fps = fps_loco
	c_run.ease_curve = "linear"
	c_run.reference_speed_px = 64.0 if heavy else 94.0
	c_run.stride_length_px = 42.0 if heavy else 48.0
	var rn_lean: float = 13.0 if heavy else 18.0
	var rn_hip: float = 36.0 if heavy else 46.0
	# 0.00 Contact (Near front strike, sharp lean)
	var r0 := _make_pose(rn_lean, 1.8, 0.4, -8.0,
		Vector3(rn_hip, 16.0, -14.0), Vector3(-rn_hip * 0.85, 42.0, 20.0),
		Vector2(-16.0, 42.0), Vector2(46.0, 62.0), 46.0,
		1.0, 0.0, 1.0, 0.0, -0.7, 0.6, -0.3, Vector2(0.8, 0.4), 8.2, 1.2, 0.6, Vector2(2.4, 0.2))
	# 0.125 Compression (Deep coiled spring, maximum crouch!)
	var r1 := _make_pose(rn_lean + 3.5, 4.4 if heavy else 3.8, 1.2, -10.5,
		Vector3(16.0, 46.0, 0.0), Vector3(-34.0, 82.0, 18.0),
		Vector2(-6.0, 54.0), Vector2(28.0, 74.0), 54.0,
		1.0, 0.0, 1.0, 0.0, 0.1, 0.0, -1.1, Vector2(1.4, 1.4), 10.2, 1.6, 0.8, Vector2(3.0, 0.8))
	# 0.25 Passing / Push-Off (Explosive drive off Near toe, Far knee drives high!)
	var r2 := _make_pose(rn_lean + 1.5, 1.4, -0.4, -7.0,
		Vector3(-rn_hip * 0.76, 14.0, 22.0), Vector3(rn_hip * 0.82, 86.0, 4.0),
		Vector2(28.0, 58.0), Vector2(-20.0, 48.0), 44.0,
		0.72, 0.0, 0.85, 0.0, 1.0, -0.2, 0.5, Vector2(1.0, -0.4), 9.4, 2.2, 0.0, Vector2(2.6, -0.5))
	# 0.375 Flight (AIRBORNE! Both legs split wide, highest silhouette, zero foot contact!)
	var r3 := _make_pose(rn_lean - 1.5, -0.8, -1.8, -5.0,
		Vector3(-rn_hip, 52.0, 24.0), Vector3(rn_hip + 4.0, 28.0, -10.0),
		Vector2(42.0, 48.0), Vector2(-34.0, 34.0), 34.0,
		0.0, 0.0, 0.0, 0.0, 0.5, -0.5, 0.9, Vector2(0.4, -1.6), 11.4, 3.4, -0.5, Vector2(3.4, -1.0))
	# 0.50 Contact (Far front strike)
	var r4 := _make_pose(rn_lean, 1.8, 0.4, -8.0,
		Vector3(-rn_hip * 0.85, 42.0, 20.0), Vector3(rn_hip, 16.0, -14.0),
		Vector2(40.0, 56.0), Vector2(-20.0, 44.0), 32.0,
		0.0, 1.0, 0.0, 1.0, 0.6, -0.7, -0.3, Vector2(0.8, 0.4), 8.2, 1.2, -0.6, Vector2(2.4, 0.2))
	# 0.625 Compression (Far leg cushions load)
	var r5 := _make_pose(rn_lean + 3.5, 4.4 if heavy else 3.8, 1.2, -10.5,
		Vector3(-34.0, 82.0, 18.0), Vector3(16.0, 46.0, 0.0),
		Vector2(24.0, 68.0), Vector2(-10.0, 54.0), 38.0,
		0.0, 1.0, 0.0, 1.0, 0.0, 0.1, -1.1, Vector2(1.4, 1.4), 10.2, 1.6, -0.8, Vector2(3.0, 0.8))
	# 0.75 Passing / Push-Off (Far toe drive, Near knee shoots forward!)
	var r6 := _make_pose(rn_lean + 1.5, 1.4, -0.4, -7.0,
		Vector3(rn_hip * 0.82, 86.0, 4.0), Vector3(-rn_hip * 0.76, 14.0, 22.0),
		Vector2(-12.0, 46.0), Vector2(32.0, 58.0), 50.0,
		0.0, 0.72, 0.0, 0.85, -0.2, 1.0, 0.5, Vector2(1.0, -0.4), 9.4, 2.2, 0.0, Vector2(2.6, -0.5))
	# 0.875 Flight (AIRBORNE split!)
	var r7 := _make_pose(rn_lean - 1.5, -0.8, -1.8, -5.0,
		Vector3(rn_hip + 4.0, 28.0, -10.0), Vector3(-rn_hip, 52.0, 24.0),
		Vector2(-26.0, 38.0), Vector2(46.0, 52.0), 56.0,
		0.0, 0.0, 0.0, 0.0, -0.5, 0.5, 0.9, Vector2(0.4, -1.6), 11.4, 3.4, 0.5, Vector2(3.4, -1.0))
	c_run.add_keyframe(0.0, r0, "ease_in")
	c_run.add_keyframe(0.125, r1, "ease_out", 0.12 if heavy else 0.0)
	c_run.add_keyframe(0.25, r2, "ease_in")
	c_run.add_keyframe(0.375, r3, "ease_out", 0.14 if agile else 0.06)
	c_run.add_keyframe(0.5, r4, "ease_in")
	c_run.add_keyframe(0.625, r5, "ease_out", 0.12 if heavy else 0.0)
	c_run.add_keyframe(0.75, r6, "ease_in")
	c_run.add_keyframe(0.875, r7, "ease_out", 0.14 if agile else 0.06)
	c_run.add_keyframe(1.0, r0.clone_pose())
	c_run.add_contact_window(true, 0.0, 0.28)
	c_run.add_contact_window(false, 0.50, 0.78)
	c_run.add_event(0.03, "footstep")
	c_run.add_event(0.53, "footstep")
	lib["run"] = c_run

	# ------------------------------------------------------------------ 4. START WALK & 5. START RUN
	var c_sw := PFPixelPoseClip.new()
	c_sw.clip_name = "start_walk"
	c_sw.duration = 0.24 if heavy else 0.18
	c_sw.loop = false
	c_sw.animation_fps = fps_loco
	var sw0 := _make_pose(11.0, 1.8 * w_bias, 0.4, -4.0,
		Vector3(-18.0, 16.0, 6.0), Vector3(22.0, 26.0, 0.0),
		Vector2(-14.0, 28.0), Vector2(28.0, 26.0), item_rest + 8.0, 1.0, 0.4, 1.0, 0.4,
		0.4, -0.3, -0.5, Vector2(1.4, 0.6), 3.4, 0.4, 0.3, Vector2(1.2, 0.2))
	c_sw.add_keyframe(0.0, id0.clone_pose(), "ease_in")
	c_sw.add_keyframe(0.45, sw0, "ease_out")
	c_sw.add_keyframe(1.0, wk0.clone_pose())
	lib["start_walk"] = c_sw

	var c_sr := PFPixelPoseClip.new()
	c_sr.clip_name = "start_run"
	c_sr.duration = 0.22 if heavy else 0.16
	c_sr.loop = false
	c_sr.animation_fps = fps_action
	var sr0 := _make_pose(24.0, 4.4, 1.0, -12.0,
		Vector3(-34.0, 38.0, 16.0), Vector3(36.0, 56.0, 0.0),
		Vector2(-26.0, 56.0), Vector2(44.0, 68.0), 58.0, 1.0, 0.0, 1.0, 0.0,
		0.9, -0.4, -1.2, Vector2(2.2, 1.6), 9.5, 1.8, 0.5, Vector2(2.8, 0.5))
	c_sr.add_keyframe(0.0, sr0, "snappy_overshoot", 0.22)
	c_sr.add_keyframe(1.0, r0.clone_pose())
	lib["start_run"] = c_sr

	# ------------------------------------------------------------------ 6. STOP (торможение пяткой + откат инерции!)
	var c_stop := PFPixelPoseClip.new()
	c_stop.clip_name = "stop"
	c_stop.duration = 0.34 if heavy else 0.24
	c_stop.loop = false
	c_stop.animation_fps = fps_action
	var stp0 := _make_pose(-10.0, 3.2 * w_bias, 0.9, 6.0,
		Vector3(32.0, 22.0, -12.0), Vector3(-22.0, 26.0, 8.0),
		Vector2(28.0, 22.0), Vector2(-18.0, 34.0), item_rest - 16.0, 1.0, 1.0, 1.0, 1.0,
		-0.9, 0.4, -0.8, Vector2(-1.6, 1.0), -2.5, 0.8, -0.7, Vector2(-2.2, 0.4))
	var stp1 := _make_pose(6.0, 1.4, 0.2, -3.0,
		Vector3(-10.0, 10.0, 0.0), Vector3(18.0, 12.0, 0.0),
		Vector2(-10.0, 26.0), Vector2(24.0, 20.0), item_rest + 4.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, 0.2, Vector2(0.5, 0.2), 3.0, 0.0, 0.3, Vector2(0.8, 0.0))
	c_stop.add_keyframe(0.0, stp0, "ease_out", 0.28)
	c_stop.add_keyframe(0.62, stp1, "ease_in_out")
	c_stop.add_keyframe(1.0, id0.clone_pose())
	c_stop.add_contact_window(true, 0.0, 1.0)
	c_stop.add_contact_window(false, 0.0, 1.0)
	c_stop.add_event(0.05, "skid_dust")
	lib["stop"] = c_stop

	# ------------------------------------------------------------------ 7. TURN (резкий разворот корпуса + хлёст плаща!)
	var c_turn := PFPixelPoseClip.new()
	c_turn.clip_name = "turn"
	c_turn.duration = 0.24 if heavy else 0.16
	c_turn.loop = false
	c_turn.animation_fps = fps_action
	var tr0 := _make_pose(-8.0, 2.8, 0.6, 8.0,
		Vector3(14.0, 30.0, 0.0), Vector3(-16.0, 26.0, 8.0),
		Vector2(34.0, 48.0), Vector2(-12.0, 40.0), item_rest - 22.0, 1.0, 0.5, 1.0, 0.5,
		0.2, 0.5, -0.6, Vector2(-1.2, 0.8), 11.0, 1.8, 1.0, Vector2(-2.6, 0.0), 0.75)
	c_turn.add_keyframe(0.0, tr0, "snappy_overshoot", 0.25)
	c_turn.add_keyframe(1.0, id0.clone_pose())
	lib["turn"] = c_turn

	# ------------------------------------------------------------------ 8. CROUCH
	var c_crouch := PFPixelPoseClip.new()
	c_crouch.clip_name = "crouch"
	c_crouch.duration = 1.4
	c_crouch.loop = true
	c_crouch.animation_fps = 12.0
	var cr0 := _make_pose(14.0, 6.4, 0.5, -10.0,
		Vector3(34.0, 74.0, 0.0), Vector3(-24.0, 66.0, 14.0),
		Vector2(-10.0, 42.0), Vector2(36.0, 46.0), 18.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.5, -1.0, Vector2(-0.6, 0.5), 4.0, 0.0, 0.2, Vector2(0.6, 0.4))
	var cr1 := cr0.clone_pose()
	cr1.bob = 1.0
	cr1.crouch = 6.9
	c_crouch.add_keyframe(0.0, cr0, "ease_in_out")
	c_crouch.add_keyframe(0.5, cr1, "ease_in_out")
	c_crouch.add_keyframe(1.0, cr0.clone_pose())
	c_crouch.add_contact_window(true, 0.0, 1.0)
	c_crouch.add_contact_window(false, 0.0, 1.0)
	lib["crouch"] = c_crouch

	# ------------------------------------------------------------------ 9-13. JUMP (Anticipation / Takeoff / Rise / Apex / Fall)
	var c_ja := PFPixelPoseClip.new()
	c_ja.clip_name = "jump_anticipation"
	c_ja.duration = 0.12 if heavy else 0.07
	c_ja.loop = false
	c_ja.animation_fps = fps_action
	var ja0 := _make_pose(16.0, 5.6, 1.2, -6.0,
		Vector3(24.0, 62.0, 0.0), Vector3(-18.0, 54.0, 10.0),
		Vector2(-32.0, 36.0), Vector2(-18.0, 42.0), 12.0, 1.0, 1.0, 1.0, 1.0,
		0.3, 0.3, -1.4, Vector2(0.0, 1.4), 5.0, -0.5, 0.0, Vector2(1.0, 1.0), 0.6)
	c_ja.add_keyframe(0.0, ja0, "ease_in")
	c_ja.add_keyframe(1.0, ja0.clone_pose())
	lib["jump_anticipation"] = c_ja

	var c_jt := PFPixelPoseClip.new()
	c_jt.clip_name = "jump_takeoff"
	c_jt.duration = 0.12
	c_jt.loop = false
	c_jt.animation_fps = fps_action
	var jt0 := _make_pose(4.0, -1.8, -1.4, 14.0,
		Vector3(-14.0, 10.0, 28.0), Vector3(34.0, 52.0, 16.0),
		Vector2(42.0, 54.0), Vector2(78.0, 42.0), 54.0, 0.0, 0.0, 0.0, 0.0,
		1.0, 0.2, 1.2, Vector2(0.4, -1.5), 3.0, -3.6, 0.0, Vector2(0.8, 2.2), 0.7)
	c_jt.add_keyframe(0.0, jt0, "ease_out")
	c_jt.add_keyframe(1.0, jt0.clone_pose())
	lib["jump_takeoff"] = c_jt

	var c_jr := PFPixelPoseClip.new()
	c_jr.clip_name = "jump_rise"
	c_jr.duration = 0.26
	c_jr.loop = false
	c_jr.animation_fps = 16.0
	var jr0 := _make_pose(9.0, -1.0, -1.0, 11.0,
		Vector3(38.0, 76.0, 16.0), Vector3(-22.0, 32.0, 24.0),
		Vector2(28.0, 52.0), Vector2(62.0, 48.0), 44.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.8, Vector2(0.0, -0.8), 4.6, -3.2, 0.2, Vector2(1.4, 2.0), 0.85)
	var jr1 := _make_pose(6.0, -0.4, -0.5, 6.0,
		Vector3(30.0, 68.0, 12.0), Vector3(-14.0, 38.0, 18.0),
		Vector2(34.0, 44.0), Vector2(72.0, 38.0), 38.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.5, Vector2(0.0, -0.4), 5.2, -1.2, 0.3, Vector2(1.2, 1.0), 0.9)
	c_jr.add_keyframe(0.0, jr0, "ease_out")
	c_jr.add_keyframe(1.0, jr1)
	lib["jump_rise"] = c_jr

	var c_jp := PFPixelPoseClip.new()
	c_jp.clip_name = "jump_apex"
	c_jp.duration = 0.18
	c_jp.loop = false
	c_jp.animation_fps = 16.0
	var jp0 := _make_pose(4.0, 0.2, -0.2, -4.0,
		Vector3(24.0, 58.0, 6.0), Vector3(-12.0, 48.0, 8.0),
		Vector2(40.0, 34.0), Vector2(86.0, 28.0), 30.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.4, Vector2.ZERO, 6.0, 1.6, 0.5, Vector2(1.2, -0.4), 1.0)
	c_jp.add_keyframe(0.0, jp0, "ease_in_out")
	c_jp.add_keyframe(1.0, jp0.clone_pose())
	lib["jump_apex"] = c_jp

	var c_fl := PFPixelPoseClip.new()
	c_fl.clip_name = "fall"
	c_fl.duration = 0.28
	c_fl.loop = true
	c_fl.animation_fps = 16.0
	var fl0 := _make_pose(6.0, 1.0, 0.4, -14.0,
		Vector3(18.0, 34.0, -8.0), Vector3(-10.0, 56.0, -6.0),
		Vector2(48.0, 24.0), Vector2(106.0, 20.0), 18.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 1.0, Vector2(0.0, 0.2), 6.2, 6.2, 0.6, Vector2(1.2, -2.8), 1.0)
	var fl1 := fl0.clone_pose()
	fl1.arm_far.x = 114.0
	fl1.cloth_lift = 7.4
	fl1.cloth_sway = -0.6
	c_fl.add_keyframe(0.0, fl0, "ease_in_out")
	c_fl.add_keyframe(0.5, fl1, "ease_in_out")
	c_fl.add_keyframe(1.0, fl0.clone_pose())
	lib["fall"] = c_fl

	# ------------------------------------------------------------------ 14-15. SOFT & HEAVY LANDING
	var c_sl := PFPixelPoseClip.new()
	c_sl.clip_name = "soft_landing"
	c_sl.duration = 0.20
	c_sl.loop = false
	c_sl.animation_fps = fps_action
	var sl0 := _make_pose(11.0, 4.2, 1.1, -8.0,
		Vector3(20.0, 48.0, 0.0), Vector3(-18.0, 42.0, 4.0),
		Vector2(-12.0, 38.0), Vector2(32.0, 40.0), 22.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, -1.0, Vector2(0.0, 1.0), 6.4, 2.2, 0.0, Vector2(0.8, 1.4), 0.8)
	c_sl.add_keyframe(0.0, sl0, "ease_out", 0.25)
	c_sl.add_keyframe(1.0, id0.clone_pose())
	c_sl.add_contact_window(true, 0.0, 1.0)
	c_sl.add_contact_window(false, 0.0, 1.0)
	lib["soft_landing"] = c_sl

	var c_hl := PFPixelPoseClip.new()
	c_hl.clip_name = "heavy_landing"
	c_hl.duration = 0.36
	c_hl.loop = false
	c_hl.animation_fps = 12.0
	var hl0 := _make_pose(20.0, 7.2, 1.8, -16.0,
		Vector3(34.0, 82.0, 0.0), Vector3(-28.0, 74.0, 12.0),
		Vector2(-24.0, 48.0), Vector2(46.0, 56.0), 10.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.4, -1.8, Vector2(0.6, 1.8), 8.6, 3.2, 0.0, Vector2(1.4, 2.2), 0.7)
	c_hl.add_keyframe(0.0, hl0, "ease_out", 0.42)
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
	var d0 := _make_pose(30.0, 5.2, 1.2, -18.0,
		Vector3(46.0, 68.0, 12.0), Vector3(-46.0, 32.0, 24.0),
		Vector2(-32.0, 24.0), Vector2(68.0, 48.0), 10.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, -1.0, Vector2(2.0, 0.4), 16.0, 3.8, 0.0, Vector2(4.6, -0.4), 0.35, 0.0, 75.0, 1.35)
	c_dsh.add_keyframe(0.0, d0, "stepped")
	c_dsh.add_keyframe(1.0, d0.clone_pose())
	lib["dash"] = c_dsh

	var c_dr := PFPixelPoseClip.new()
	c_dr.clip_name = "dash_recovery"
	c_dr.duration = 0.20
	c_dr.loop = false
	c_dr.animation_fps = fps_action
	c_dr.add_keyframe(0.0, stp0.clone_pose(), "ease_out", 0.20)
	c_dr.add_keyframe(1.0, id0.clone_pose())
	c_dr.add_contact_window(true, 0.0, 1.0)
	c_dr.add_contact_window(false, 0.0, 1.0)
	lib["dash_recovery"] = c_dr

	# ------------------------------------------------------------------ 18-21. ATTACKS (Anticipation / Action / Recovery + Unified Strike)
	var a_wind := _make_pose(-16.0 if agile else -22.0, 2.4 * w_bias, 0.6, 12.0,
		Vector3(-18.0, 18.0, 0.0), Vector3(26.0, 20.0, 0.0),
		Vector2(158.0 if agile else 170.0, 42.0), Vector2(58.0, 66.0),
		218.0 if agile else 232.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 1.2, Vector2(-1.6, 0.4),
		-3.2, 0.5, -0.5, Vector2(-1.8, 0.2), 0.35, 0.0, 75.0, 0.90)
	var a_hit := _make_pose(24.0 if agile else 28.0, 3.6 * w_bias, 1.0, -9.0,
		Vector3(32.0, 26.0, 0.0), Vector3(-28.0, 16.0, 10.0),
		Vector2(74.0, 6.0), Vector2(-28.0, 32.0),
		72.0, 1.0, 0.75, 1.0, 0.75, 0.0, 0.8, -0.8, Vector2(2.6, 0.6),
		12.0, 2.2, 0.8, Vector2(3.4, 0.4), 0.25, 1.0, 108.0 if agile else 124.0, 1.50, Vector2(3.0, 0.0))
	var a_follow := _make_pose(17.0, 2.2 * w_bias, 0.4, -6.0,
		Vector3(26.0, 20.0, 0.0), Vector3(-22.0, 14.0, 6.0),
		Vector2(40.0, 18.0), Vector2(-18.0, 26.0),
		34.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.3, -0.4, Vector2(1.4, 0.2),
		7.2, 1.0, 0.4, Vector2(1.8, 0.2), 0.60, 0.32, 58.0, 1.0, Vector2(1.8, 0.0))

	var c_aa := PFPixelPoseClip.new()
	c_aa.clip_name = "attack_anticipation"
	c_aa.duration = 0.48 if heavy else 0.14
	c_aa.loop = false
	c_aa.animation_fps = fps_action
	c_aa.add_keyframe(0.0, id0.clone_pose(), "ease_out")
	c_aa.add_keyframe(0.65, a_wind, "stepped", 0.90)  # Чёткое удержание пика замаха (Anticipation Hold!)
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
	c_act.add_keyframe(0.22, a_hit, "ease_out", 0.40)  # Резкий 1-кадровый удар со смазом!
	c_act.add_keyframe(1.0, a_follow)
	c_act.add_event(0.24, "strike_hit")
	lib["attack_action"] = c_act

	var c_ar := PFPixelPoseClip.new()
	c_ar.clip_name = "attack_recovery"
	c_ar.duration = 0.56 if heavy else 0.22
	c_ar.loop = false
	c_ar.animation_fps = fps_action
	c_ar.add_keyframe(0.0, a_follow.clone_pose(), "ease_in_out", 0.35 if heavy else 0.15)
	c_ar.add_keyframe(1.0, id0.clone_pose())
	c_ar.add_contact_window(true, 0.0, 1.0)
	c_ar.add_contact_window(false, 0.0, 1.0)
	lib["attack_recovery"] = c_ar

	# Полный боевой удар «strike» (для верхнего слоя героя): резкий замах -> 1-кадровый контакт -> вынос -> возврат
	var c_str := PFPixelPoseClip.new()
	c_str.clip_name = "strike"
	c_str.duration = 0.52 if heavy else 0.34
	c_str.loop = false
	c_str.animation_fps = 20.0
	c_str.add_keyframe(0.0, id0.clone_pose(), "ease_in")
	c_str.add_keyframe(0.20, a_wind.clone_pose(), "stepped", 0.65)
	c_str.add_keyframe(0.32, a_hit.clone_pose(), "ease_out", 0.35, {"arms": "stepped", "item": "stepped"})
	c_str.add_keyframe(0.62, a_follow.clone_pose(), "ease_in_out", 0.18)
	c_str.add_keyframe(1.0, id0.clone_pose())
	c_str.add_event(0.31, "strike_hit")
	lib["strike"] = c_str

	# ------------------------------------------------------------------ 22-25. HURT, STAGGER, DEATH, INTERACTION
	var h_pose := _make_pose(-22.0, 2.6, 0.8, 18.0,
		Vector3(-10.0, 20.0, 0.0), Vector3(18.0, 18.0, -8.0),
		Vector2(-32.0, 48.0), Vector2(-14.0, 40.0), -12.0, 1.0, 0.6, 1.0, 0.6,
		0.0, -0.5, 1.4, Vector2(-2.2, 0.4), -3.5, 1.5, -0.9, Vector2(-2.8, 0.6), 0.5)
	var c_hurt := PFPixelPoseClip.new()
	c_hurt.clip_name = "hurt"
	c_hurt.duration = 0.24
	c_hurt.loop = false
	c_hurt.animation_fps = 16.0
	c_hurt.add_keyframe(0.0, h_pose, "ease_out", 0.35)
	c_hurt.add_keyframe(1.0, id0.clone_pose())
	lib["hurt"] = c_hurt

	var c_stag := PFPixelPoseClip.new()
	c_stag.clip_name = "stagger"
	c_stag.duration = 0.34 if heavy else 0.26
	c_stag.loop = false
	c_stag.animation_fps = 12.0
	var stg1 := h_pose.clone_pose()
	stg1.lean_deg = -14.0
	stg1.crouch = 4.0
	stg1.leg_near = Vector3(-24.0, 32.0, 4.0)
	c_stag.add_keyframe(0.0, h_pose.clone_pose(), "ease_out", 0.30)
	c_stag.add_keyframe(0.55, stg1, "ease_in_out")
	c_stag.add_keyframe(1.0, id0.clone_pose())
	lib["stagger"] = c_stag

	var c_death := PFPixelPoseClip.new()
	c_death.clip_name = "death"
	c_death.duration = 0.58 if heavy else 0.46
	c_death.loop = false
	c_death.animation_fps = 12.0
	var d_mid := _make_pose(16.0, 7.6, 1.2, -16.0,
		Vector3(38.0, 88.0, 0.0), Vector3(-16.0, 80.0, 10.0),
		Vector2(22.0, 28.0), Vector2(40.0, 24.0), 64.0, 1.0, 1.0, 0.6, 0.6,
		0.0, 0.0, -1.6, Vector2(0.5, 1.2), 4.0, 0.5, 0.0, Vector2(0.8, 1.2), 0.5)
	var d_end := _make_pose(34.0, 11.4, 1.8, -28.0,
		Vector3(54.0, 112.0, 0.0), Vector3(-20.0, 96.0, 14.0),
		Vector2(38.0, 16.0), Vector2(56.0, 20.0), 84.0, 0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, -2.0, Vector2(1.2, 1.6), 2.5, 0.0, 0.0, Vector2(1.0, 1.8), 0.3)
	c_death.add_keyframe(0.0, h_pose.clone_pose(), "ease_in")
	c_death.add_keyframe(0.45, d_mid, "ease_out", 0.25)
	c_death.add_keyframe(1.0, d_end)
	lib["death"] = c_death

	var c_int := PFPixelPoseClip.new()
	c_int.clip_name = "interaction"
	c_int.duration = 0.44
	c_int.loop = false
	c_int.animation_fps = 16.0
	var in0 := _make_pose(9.0, 1.2, -0.3, 6.0,
		Vector3(-10.0, 10.0, 0.0), Vector3(18.0, 12.0, 0.0),
		Vector2(82.0, 26.0), Vector2(48.0, 32.0), 78.0, 1.0, 1.0, 1.0, 1.0,
		0.0, 0.0, 0.5, Vector2(1.0, 0.0), 2.6, 0.0, 0.2, Vector2(0.4, -0.2), 0.9, 0.0, 75.0, 1.35)
	c_int.add_keyframe(0.0, id0.clone_pose(), "ease_out")
	c_int.add_keyframe(0.42, in0, "ease_in_out", 0.35)
	c_int.add_keyframe(1.0, id0.clone_pose())
	c_int.add_event(0.42, "interact_trigger")
	lib["interaction"] = c_int

	# ------------------------------------------------------------------ АДДИТИВНЫЕ КЛИПЫ (относительно нейтральной референсной позы!)
	var ref_z := PFPixelPose.new()
	ref_z.arm_near = Vector2.ZERO
	ref_z.arm_far = Vector2.ZERO
	ref_z.leg_near = Vector3.ZERO
	ref_z.leg_far = Vector3.ZERO
	ref_z.item_angle_deg = 0.0
	ref_z.accent_glow = 0.0

	var c_ab := PFPixelPoseClip.new()
	c_ab.clip_name = "add_breath"
	c_ab.duration = 2.4
	c_ab.loop = true
	c_ab.is_additive = true
	c_ab.reference_pose = ref_z
	var ab0 := ref_z.clone_pose()
	var ab1 := ref_z.clone_pose()
	ab1.bob = 0.55
	ab1.shoulder_shrug = -0.45
	ab1.lean_deg = 0.8
	var ab2 := ref_z.clone_pose()
	ab2.bob = -0.45
	ab2.shoulder_shrug = 0.45
	ab2.lean_deg = -0.5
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
	al1.crouch = 3.2
	al1.bob = 1.1
	al1.lean_deg = 6.5
	al1.shoulder_shrug = -1.2
	al1.head_deg = -7.0
	al1.arm_near = Vector2(-8.0, 12.0)
	c_al.add_keyframe(0.0, al1, "ease_out", 0.22)
	c_al.add_keyframe(1.0, ref_z.clone_pose())
	lib["add_land_impact"] = c_al

	var c_ah := PFPixelPoseClip.new()
	c_ah.clip_name = "add_hurt_flinch"
	c_ah.duration = 0.22
	c_ah.loop = false
	c_ah.is_additive = true
	c_ah.reference_pose = ref_z
	var ah1 := ref_z.clone_pose()
	ah1.lean_deg = -14.0
	ah1.head_deg = 14.0
	ah1.shoulder_shrug = 1.2
	ah1.arm_near = Vector2(-18.0, 16.0)
	ah1.arm_far = Vector2(-14.0, 14.0)
	c_ah.add_keyframe(0.0, ah1, "ease_out", 0.25)
	c_ah.add_keyframe(1.0, ref_z.clone_pose())
	lib["add_hurt_flinch"] = c_ah

	var c_at := PFPixelPoseClip.new()
	c_at.clip_name = "add_turn_lean"
	c_at.duration = 0.18
	c_at.loop = false
	c_at.is_additive = true
	c_at.reference_pose = ref_z
	var at1 := ref_z.clone_pose()
	at1.lean_deg = -9.0
	at1.head_deg = 8.0
	at1.cloth_flare = 7.0
	c_at.add_keyframe(0.0, at1, "ease_out")
	c_at.add_keyframe(1.0, ref_z.clone_pose())
	lib["add_turn_lean"] = c_at

	return lib
