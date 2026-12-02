class_name HeroController
extends Node2D
## Герой шоукейса «Ниже звона» — Настройщик колоколов:
## Полная связка боевых модулей Pixel Forge:
## - PFPixelSkeleton2D + PFPixelSkin2D (2.0 Pixel Skinning System, профиль bell_tuner);
## - PFLayeredAnimator2D (2 слоя PFPixelPoseClip: base locomotion + upper attack с событиями);
## - PFFootStepper2D (IK-адаптация обеих ступней к ступеням комнат);
## - PFHeadLook2D (взгляд к ближайшему колоколу / Дозорному);
## - PFProceduralRig2D (приседание при приземлении, инерция и наклон без mixel-вращения);
## - PFDropShadow2D (контактная пиксельная тень, зависящая от высоты прыжка).

signal strike_impact(world_pos: Vector2, facing_dir: float, reach_px: float)
signal step_sound_requested(heavy: bool)
signal dash_sound_requested()
signal swing_sound_requested()
signal hp_changed(hp: int, max_hp: int)

const MOVE_SPEED := 94.0
const RUN_ACCEL := 720.0
const RUN_DECEL := 860.0
const GRAVITY := 580.0
const JUMP_VEL := -228.0
const DASH_SPEED := 224.0
const DASH_DUR := 0.16
const DASH_COOLDOWN := 0.42
const COYOTE_TIME := 0.10
const JUMP_BUFFER := 0.10

var velocity: Vector2 = Vector2.ZERO
var facing_left: bool = false
var on_floor: bool = true
var max_hp: int = 3
var hp: int = 3
var bounds_min_x: float = 22.0
var bounds_max_x: float = 696.0

# AI/QA override controls
var input_override_active: bool = false
var override_move_x: float = 0.0
var override_jump: bool = false
var override_attack: bool = false
var override_dash: bool = false

var skeleton: PFPixelSkeleton2D = null
var skin: PFPixelSkin2D = null
var animator: PFLayeredAnimator2D = null
var foot_stepper: PFFootStepper2D = null
var head_look: PFHeadLook2D = null
var proc_rig: PFProceduralRig2D = null
var drop_shadow: PFDropShadow2D = null

var _terrain_sampler: Callable = Callable()
var _look_target_provider: Callable = Callable()
var _current_base_clip: String = ""
var _coyote_t: float = 0.0
var _jump_buf_t: float = 0.0
var _dash_t: float = 0.0
var _dash_cd: float = 0.0
var _attack_cd: float = 0.0
var _invuln_t: float = 0.0
var _dust: Array[Dictionary] = []
var _was_on_floor: bool = true


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_build_rig()
	_build_pose_clips()
	_play_base("idle", 0.0)


func _build_rig() -> void:
	# 1. Контактная тень под ступнями
	drop_shadow = PFDropShadow2D.new()
	drop_shadow.name = "HeroShadow"
	drop_shadow.preset_name = "contact_oval"
	drop_shadow.cast_silhouette = false
	drop_shadow.contact_radius = Vector2(9.0, 2.5)
	drop_shadow.shadow_color = Color(0.03, 0.04, 0.10, 0.62)
	add_child(drop_shadow)

	# 2. Анатомический скелет
	skeleton = PFPixelSkeleton2D.new()
	skeleton.name = "HeroSkeleton"
	skeleton.profile = PFRigProfile.builtin("bell_tuner")
	skeleton.pose_smooth_speed = 20.0
	skeleton.preview_idle_in_editor = false
	add_child(skeleton)

	# 3. Пиксельный скиннинг (1:1 SubViewport + selout + relight + hit flash)
	skin = PFPixelSkin2D.new()
	skin.name = "HeroSkin"
	skin.profile_preset = "bell_tuner"
	skin.selout_lit_mix = 0.46
	skin.relight_key_amt = 0.25
	skin.relight_rim_amt = 0.34
	add_child(skin)
	skin.skeleton_path = skin.get_path_to(skeleton)

	# 4. Многослойный аниматор поз (base locomotion + upper attack)
	animator = PFLayeredAnimator2D.new()
	animator.name = "HeroAnimator"
	add_child(animator)
	animator.skeleton_path = animator.get_path_to(skeleton)
	animator.add_pose_layer("base", 0, PFPixelPose.MASK_ALL)
	animator.add_pose_layer("upper", 10, PFPixelPose.MASK_UPPER | PFPixelPose.MASK_ARMS | PFPixelPose.MASK_ITEM)
	animator.frame_event.connect(_on_anim_event)

	# 5. IK-адаптация ног к ступеням комнат
	foot_stepper = PFFootStepper2D.new()
	foot_stepper.name = "HeroFootIK"
	foot_stepper.draw_standalone_legs = false
	foot_stepper.foot_rest_offset_x = Vector2(-3.5, 4.0)
	foot_stepper.step_trigger_dist = 7.0
	foot_stepper.step_height_px = 4.5
	foot_stepper.step_duration = 0.12
	add_child(foot_stepper)
	foot_stepper.skeleton_path = foot_stepper.get_path_to(skeleton)

	# 6. Поворот головы к точке интереса
	head_look = PFHeadLook2D.new()
	head_look.name = "HeroHeadLook"
	head_look.position = Vector2(0.0, -34.0)
	head_look.use_target_node = false
	head_look.skeleton_look_weight = 0.65
	head_look.max_up_deg = 28.0
	head_look.max_down_deg = 24.0
	add_child(head_look)
	head_look.skeleton_path = head_look.get_path_to(skeleton)

	# 7. Процедурный риг (инерция при остановке, squash при приземлении — напрямую в скелет!)
	proc_rig = PFProceduralRig2D.new()
	proc_rig.name = "HeroProcedural"
	proc_rig.preset_name = "samurai_poise"
	proc_rig.auto_read_parent_body = false
	proc_rig.tilt_max_deg = 5.0
	proc_rig.land_squash = 0.22
	proc_rig.jump_stretch = 0.14
	add_child(proc_rig)
	proc_rig.skeleton_path = proc_rig.get_path_to(skeleton)


func _build_pose_clips() -> void:
	# Idle (плавное дыхание + моргание)
	var c_idle := PFPixelPoseClip.new()
	c_idle.clip_name = "idle"
	c_idle.duration = 2.4
	c_idle.loop = true
	c_idle.ease_curve = "ease_in_out"
	for i in 9:
		var u: float = float(i) / 8.0
		c_idle.add_keyframe(u, PFPixelPose.preset_idle(u * TAU))
	animator.register_pose_clip(c_idle)

	# Run (8 ключей полного 4-тактного бега + 2 точных события footstep)
	var c_run := PFPixelPoseClip.new()
	c_run.clip_name = "run"
	c_run.duration = 0.56
	c_run.loop = true
	c_run.ease_curve = "linear"
	for i in 9:
		var u: float = float(i) / 8.0
		c_run.add_keyframe(u, PFPixelPose.preset_run(u))
	c_run.add_event(0.24, "footstep")
	c_run.add_event(0.74, "footstep")
	animator.register_pose_clip(c_run)

	# Jump Up
	var c_jump := PFPixelPoseClip.new()
	c_jump.clip_name = "jump_up"
	c_jump.duration = 0.25
	c_jump.loop = false
	c_jump.add_keyframe(0.0, PFPixelPose.preset_air(-0.95))
	c_jump.add_keyframe(1.0, PFPixelPose.preset_air(-0.25))
	animator.register_pose_clip(c_jump)

	# Fall
	var c_fall := PFPixelPoseClip.new()
	c_fall.clip_name = "fall"
	c_fall.duration = 0.28
	c_fall.loop = true
	c_fall.add_keyframe(0.0, PFPixelPose.preset_air(0.45))
	c_fall.add_keyframe(1.0, PFPixelPose.preset_air(0.95))
	animator.register_pose_clip(c_fall)

	# Dash
	var c_dash := PFPixelPoseClip.new()
	c_dash.clip_name = "dash"
	c_dash.duration = DASH_DUR
	c_dash.loop = false
	c_dash.add_keyframe(0.0, PFPixelPose.preset_dash())
	c_dash.add_keyframe(1.0, PFPixelPose.preset_dash())
	animator.register_pose_clip(c_dash)

	# Tuning-Fork Strike (upper body layer override with exact strike_hit event!)
	var c_atk := PFPixelPoseClip.new()
	c_atk.clip_name = "strike"
	c_atk.duration = 0.36
	c_atk.loop = false
	c_atk.ease_curve = "linear"
	for i in 9:
		var u: float = float(i) / 8.0
		c_atk.add_keyframe(u, PFPixelPose.preset_attack(u))
	c_atk.add_event(0.32, "strike_hit")
	animator.register_pose_clip(c_atk)


func configure_room(terrain_cb: Callable, min_x: float, max_x: float, spawn_x: float, face_left: bool = false) -> void:
	_terrain_sampler = terrain_cb
	bounds_min_x = min_x
	bounds_max_x = max_x
	facing_left = face_left
	velocity = Vector2.ZERO
	on_floor = true
	_was_on_floor = true
	_dash_t = 0.0
	var gy: float = _sample_ground(spawn_x)
	global_position = Vector2(spawn_x, gy)
	if skin != null:
		skin.set_facing_left(facing_left)
	if foot_stepper != null:
		foot_stepper.set_ground_sampler(terrain_cb)
		foot_stepper.snap_feet_to_ground()
	if skeleton != null:
		skeleton.solve()


func set_look_target_provider(cb: Callable) -> void:
	_look_target_provider = cb


func trigger_attack() -> void:
	if _attack_cd > 0.0:
		return
	_attack_cd = 0.34
	swing_sound_requested.emit()
	if animator != null:
		animator.play_pose("strike", "upper", 0.04)


func trigger_dash() -> void:
	if _dash_cd > 0.0 or _dash_t > 0.0:
		return
	_dash_t = DASH_DUR
	_dash_cd = DASH_COOLDOWN
	var dir: float = -1.0 if facing_left else 1.0
	velocity.x = dir * DASH_SPEED
	velocity.y = 0.0
	dash_sound_requested.emit()
	_spawn_dust(global_position + Vector2(-dir * 4.0, -2.0), 7, -dir)


func take_damage(amount: int, from_x: float) -> void:
	if _invuln_t > 0.0 or _dash_t > 0.0:
		return
	hp = maxi(1, hp - amount) # В шоукейсе герой не «мягко-лочится», но ощущает удар!
	_invuln_t = 0.85
	var kb_dir: float = -1.0 if global_position.x < from_x else 1.0
	velocity = Vector2(kb_dir * 115.0, -110.0)
	on_floor = false
	if proc_rig != null:
		proc_rig.trigger_bump(Vector2(kb_dir, -0.4), 1.3)
	var mgr: PFJuiceManager = PFJuiceManager.find(get_tree())
	if mgr != null:
		mgr.play_preset("light_hit", skin, Vector2(kb_dir, 0.0))
	hp_changed.emit(hp, max_hp)


func get_weapon_tip_world() -> Vector2:
	if skeleton != null:
		return skeleton.get_joint_world("item_tip")
	return global_position + Vector2(-18.0 if facing_left else 18.0, -24.0)


func _sample_ground(wx: float) -> float:
	if _terrain_sampler.is_valid():
		return float(_terrain_sampler.call(wx))
	return 216.0


func _play_base(clip_name: String, fade_sec: float = 0.07) -> void:
	if clip_name == _current_base_clip:
		return
	_current_base_clip = clip_name
	if animator != null:
		animator.play_pose(clip_name, "base", fade_sec)


func _on_anim_event(_layer: String, _clip: String, _frame: int, ev: String) -> void:
	if ev == "footstep" and on_floor:
		step_sound_requested.emit(false)
		_spawn_dust(global_position + Vector2(0.0, -1.0), 3, -signf(velocity.x))
	elif ev == "strike_hit":
		var dir: float = -1.0 if facing_left else 1.0
		var hit_p: Vector2 = global_position + Vector2(dir * 24.0, -22.0)
		strike_impact.emit(hit_p, dir, 36.0)
		_spawn_dust(hit_p, 5, dir)


func _spawn_dust(wpos: Vector2, count: int, dir_x: float) -> void:
	for _i in count:
		_dust.append({
			"pos": to_local(wpos) + Vector2(randf_range(-3.0, 3.0), randf_range(-2.0, 0.0)),
			"vel": Vector2(dir_x * randf_range(10.0, 34.0) + randf_range(-8.0, 8.0), randf_range(-22.0, -5.0)),
			"life": randf_range(0.18, 0.34),
			"max_life": 0.34,
		})


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return

	_attack_cd = maxf(0.0, _attack_cd - dt)
	_dash_cd = maxf(0.0, _dash_cd - dt)
	_invuln_t = maxf(0.0, _invuln_t - dt)
	_coyote_t = maxf(0.0, _coyote_t - dt)
	_jump_buf_t = maxf(0.0, _jump_buf_t - dt)

	# 1. Ввод игрока или QA-драйвера
	var move_x: float = 0.0
	var want_jump: bool = false
	var want_attack: bool = false
	var want_dash: bool = false
	if input_override_active:
		move_x = clampf(override_move_x, -1.0, 1.0)
		want_jump = override_jump
		want_attack = override_attack
		want_dash = override_dash
		override_jump = false
		override_attack = false
		override_dash = false
	else:
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			move_x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			move_x += 1.0
		if Input.is_action_just_pressed("ui_accept") or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_SPACE):
			if on_floor or _coyote_t > 0.0:
				want_jump = true
		if Input.is_key_pressed(KEY_J) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			want_attack = true
		if Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_K):
			want_dash = true

	if want_jump:
		_jump_buf_t = JUMP_BUFFER
	if want_attack:
		trigger_attack()
	if want_dash:
		trigger_dash()

	# 2. Движение и физика шагов по рельефу комнат
	if _dash_t > 0.0:
		_dash_t = maxf(0.0, _dash_t - dt)
		velocity.y = 0.0
	else:
		if absf(move_x) > 0.08:
			facing_left = move_x < 0.0
			velocity.x = move_toward(velocity.x, move_x * MOVE_SPEED, RUN_ACCEL * dt)
		else:
			velocity.x = move_toward(velocity.x, 0.0, RUN_DECEL * dt)

		if _jump_buf_t > 0.0 and (on_floor or _coyote_t > 0.0):
			velocity.y = JUMP_VEL
			on_floor = false
			_coyote_t = 0.0
			_jump_buf_t = 0.0
			_spawn_dust(global_position, 5, 0.0)
			if proc_rig != null:
				proc_rig.trigger_squash(0.16)

		if not on_floor:
			velocity.y = minf(340.0, velocity.y + GRAVITY * dt)

	var next_x: float = clampf(global_position.x + velocity.x * dt, bounds_min_x, bounds_max_x)
	var ground_y: float = _sample_ground(next_x)
	var next_y: float = global_position.y + velocity.y * dt

	if on_floor:
		# Плавный шаг по ступеням (высота ступени 8px)
		if absf(ground_y - global_position.y) <= 10.5:
			next_y = PFGrid.damp_float(global_position.y, ground_y, 26.0, dt)
			if absf(next_y - ground_y) < 0.6:
				next_y = ground_y
			velocity.y = 0.0
			_coyote_t = COYOTE_TIME
		elif ground_y > global_position.y + 10.5:
			on_floor = false
			_coyote_t = COYOTE_TIME
	else:
		if next_y >= ground_y and velocity.y >= 0.0:
			next_y = ground_y
			on_floor = true
			if not _was_on_floor and velocity.y > 75.0:
				step_sound_requested.emit(true)
				_spawn_dust(Vector2(next_x, ground_y), 6, 0.0)
				if proc_rig != null:
					proc_rig.trigger_land(clampf(velocity.y / 260.0, 0.45, 1.3))
			velocity.y = 0.0

	_was_on_floor = on_floor
	global_position = Vector2(next_x, next_y)

	# 3. Выбор базового клипа анимации
	if _dash_t > 0.0:
		_play_base("dash", 0.03)
	elif not on_floor:
		_play_base("jump_up" if velocity.y < 0.0 else "fall", 0.05)
	elif absf(velocity.x) > 12.0:
		_play_base("run", 0.06)
	else:
		_play_base("idle", 0.09)

	# 4. Синхронизация всех 6 модулей Pixel Forge на герое
	if skin != null:
		skin.set_facing_left(facing_left)

	if proc_rig != null:
		proc_rig.set_external_velocity(velocity, on_floor)

	if foot_stepper != null:
		foot_stepper.facing_left = facing_left
		if not on_floor and skeleton != null:
			skeleton.clear_foot_ik()

	if drop_shadow != null:
		var h_above: float = maxf(0.0, ground_y - global_position.y)
		drop_shadow.height_px = h_above
		drop_shadow.position = Vector2(0.0, h_above)

	if head_look != null:
		var default_look := global_position + Vector2(-56.0 if facing_left else 56.0, -34.0)
		var look_tgt: Vector2 = default_look
		if _look_target_provider.is_valid():
			var cand: Variant = _look_target_provider.call(global_position)
			if cand is Vector2:
				var cv: Vector2 = cand as Vector2
				# Смотрим к цели, если она перед героем или достаточно близко
				var dx: float = cv.x - global_position.x
				var same_side: bool = (dx <= 18.0) if facing_left else (dx >= -18.0)
				if same_side and cv.distance_to(global_position) < 160.0:
					look_tgt = cv
		head_look.manual_target_world = look_tgt

	# 5. Обновление пиксельной пыли шагов
	var alive: Array[Dictionary] = []
	for d in _dust:
		d["life"] = float(d["life"]) - dt
		if float(d["life"]) > 0.0:
			d["pos"] = (d["pos"] as Vector2) + (d["vel"] as Vector2) * dt
			d["vel"] = (d["vel"] as Vector2) * 0.92
			alive.append(d)
	_dust = alive
	if not _dust.is_empty():
		queue_redraw()
	else:
		queue_redraw()


func _draw() -> void:
	for d in _dust:
		var p: Vector2 = PFGrid.snap_vec2(d["pos"] as Vector2)
		var a: float = clampf(float(d["life"]) / float(d["max_life"]), 0.0, 1.0)
		var sz: float = 2.0 if a > 0.5 else 1.0
		draw_rect(Rect2(p, Vector2(sz, sz)), Color(0.76, 0.84, 0.92, a * 0.65))
