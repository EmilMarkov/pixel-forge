class_name WatchmanEnemy
extends Node2D
## Дозорный колокольни — тяжёлый боевой противник (Pixel Forge v3 Hybrid Animation System):
## - Стиль "heavy_watchman" (Blasphemous: массивная поступь 12 FPS, выраженная масса, глубокий замах с удержанием!);
## - Единый PFAnimationController2D с синхронизацией фазы шага (нулевое скольжение стоп!) и Contact IK & Foot Locking;
## - Чёткий красный телеграф замаха (set_telegraph), аддитивная отдача при попадании и драматичное поражение.

signal defeated(world_pos: Vector2)
signal attack_hit_check(world_pos: Vector2, facing_dir: float, reach_px: float)
signal swing_sound_requested()

enum State { PATROL, WINDUP, SWING, RECOVER, STAGGER, DEFEATED }

const PATROL_MIN_X := 248.0
const PATROL_MAX_X := 424.0
const PATROL_SPEED := 36.0
const DETECT_RANGE := 132.0
const ATTACK_RANGE := 52.0

var state: State = State.PATROL
var hp: int = 3
var max_hp: int = 3
var facing_left: bool = true
var velocity_x: float = 0.0

var anim_controller: PFAnimationController2D = null
var skeleton: PFPixelSkeleton2D = null
var skin: PFPixelSkin2D = null
var animator: PFLayeredAnimator2D = null
var foot_stepper: PFFootStepper2D = null
var drop_shadow: PFDropShadow2D = null

var _terrain_sampler: Callable = Callable()
var _target_node: Node2D = null
var _state_t: float = 0.0
var _patrol_dir: float = -1.0
var _hit_emitted: bool = false
var _sparks: Array[Dictionary] = []


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_build_rig()


func _build_rig() -> void:
	drop_shadow = PFDropShadow2D.new()
	drop_shadow.name = "WatchmanShadow"
	drop_shadow.preset_name = "contact_oval"
	drop_shadow.cast_silhouette = false
	drop_shadow.contact_radius = Vector2(11.0, 3.0)
	drop_shadow.shadow_color = Color(0.03, 0.03, 0.09, 0.65)
	add_child(drop_shadow)

	skeleton = PFPixelSkeleton2D.new()
	skeleton.name = "WatchmanSkeleton"
	skeleton.profile = PFRigProfile.builtin("cathedral_watchman")
	skeleton.facing_left = true
	skeleton.enable_direct_smoothing = false
	skeleton.pelvis_adaptation_enabled = true
	skeleton.preview_idle_in_editor = false
	add_child(skeleton)

	skin = PFPixelSkin2D.new()
	skin.name = "WatchmanSkin"
	skin.profile_preset = "cathedral_watchman"
	skin.selout_lit_mix = 0.44
	skin.relight_key_amt = 0.22
	skin.relight_rim_amt = 0.30
	add_child(skin)
	skin.skeleton_path = skin.get_path_to(skeleton)

	animator = PFLayeredAnimator2D.new()
	animator.name = "WatchmanAnimator"
	add_child(animator)
	animator.skeleton_path = animator.get_path_to(skeleton)

	foot_stepper = PFFootStepper2D.new()
	foot_stepper.name = "WatchmanFootIK"
	foot_stepper.mode = PFFootStepper2D.StepperMode.HYBRID_CONTACT_LOCK
	foot_stepper.draw_standalone_legs = false
	foot_stepper.enable_foot_locking = true
	add_child(foot_stepper)
	foot_stepper.skeleton_path = foot_stepper.get_path_to(skeleton)

	anim_controller = PFAnimationController2D.new()
	anim_controller.name = "WatchmanAnimController"
	anim_controller.animation_mode = PFAnimationController2D.AnimationMode.HYBRID
	anim_controller.movement_style = "heavy_watchman"
	anim_controller.distance_sync_locomotion = true
	anim_controller.walk_speed_threshold = 4.0
	anim_controller.run_speed_threshold = 58.0
	anim_controller.ik_master_weight = 1.0
	anim_controller.procedural_weight = 0.35
	add_child(anim_controller)
	anim_controller.rebind_components(animator, skeleton, skin, foot_stepper, null, null)
	anim_controller.setup_standard_library("heavy_watchman")


func setup(terrain_cb: Callable, target: Node2D, spawn_x: float) -> void:
	_terrain_sampler = terrain_cb
	_target_node = target
	hp = max_hp
	state = State.PATROL
	facing_left = true
	var gy: float = _sample_y(spawn_x)
	global_position = Vector2(spawn_x, gy)
	if foot_stepper != null:
		foot_stepper.set_ground_sampler(terrain_cb)
	if skin != null:
		skin.set_telegraph(0.0)
		skin.set_flash(0.0)
	if anim_controller != null:
		anim_controller.auto_locomotion_enabled = true
		anim_controller.set_motion_state(Vector2.ZERO, true, true, false, false)
		anim_controller.notify_teleport()
		anim_controller.step_pipeline(0.016)


func _sample_y(wx: float) -> float:
	if not _terrain_sampler.is_valid():
		return 222.0
	var r: Variant = _terrain_sampler.call(wx)
	if r is Dictionary:
		return float((r as Dictionary).get("y", 222.0))
	return float(r)


func is_alive() -> bool:
	return state != State.DEFEATED


func take_hit(from_x: float, damage: int = 1) -> bool:
	if state == State.DEFEATED:
		return false
	hp = maxi(0, hp - damage)
	var kb_dir: float = 1.0 if global_position.x >= from_x else -1.0
	velocity_x = kb_dir * 78.0
	_spawn_sparks(Vector2(0.0, -24.0), 10 if hp > 0 else 22)

	var mgr: PFJuiceManager = PFJuiceManager.find(get_tree())
	if mgr != null:
		mgr.play_preset("boss_finisher" if hp <= 0 else "heavy_crit", skin, Vector2(kb_dir, 0.0))

	if hp <= 0:
		state = State.DEFEATED
		_state_t = 0.0
		if skin != null:
			skin.set_telegraph(0.0)
		if anim_controller != null:
			anim_controller.auto_locomotion_enabled = false
			anim_controller.force_base_clip("death", 0.05)
		defeated.emit(global_position)
	else:
		state = State.STAGGER
		_state_t = 0.30
		if skin != null:
			skin.set_telegraph(0.0)
		if anim_controller != null:
			anim_controller.auto_locomotion_enabled = false
			anim_controller.force_base_clip("stagger", 0.03)
			anim_controller.trigger_additive("add_hurt_flinch", 0.9)
	return true


func force_telegraph_pose() -> void:
	if state == State.DEFEATED:
		return
	state = State.WINDUP
	_state_t = 0.48
	_hit_emitted = false
	if skin != null:
		skin.set_telegraph(1.0, Color("#f23c38"))
	if anim_controller != null:
		anim_controller.auto_locomotion_enabled = false
		anim_controller.force_base_clip("attack_anticipation", 0.04)


func _spawn_sparks(local_p: Vector2, count: int) -> void:
	for i in count:
		var ang: float = randf_range(-PI * 0.9, -0.1)
		var spd: float = randf_range(34.0, 96.0)
		_sparks.append({
			"pos": local_p + Vector2(randf_range(-4.0, 4.0), randf_range(-4.0, 4.0)),
			"vel": Vector2(cos(ang), sin(ang)) * spd,
			"life": randf_range(0.22, 0.50),
			"max_life": 0.50,
			"col": Color("#fff0b5") if (i % 2 == 0) else Color("#88f0e2"),
		})


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return

	var dist_to_hero: float = 999.0
	var hero_dx: float = -100.0
	if _target_node != null and is_instance_valid(_target_node):
		hero_dx = _target_node.global_position.x - global_position.x
		dist_to_hero = absf(hero_dx)

	match state:
		State.PATROL:
			if anim_controller != null:
				anim_controller.auto_locomotion_enabled = true
			if skin != null:
				skin.set_telegraph(0.0)
			if dist_to_hero <= ATTACK_RANGE:
				facing_left = hero_dx < 0.0
				state = State.WINDUP
				_state_t = 0.48
				_hit_emitted = false
				velocity_x = 0.0
				if anim_controller != null:
					anim_controller.auto_locomotion_enabled = false
					anim_controller.force_base_clip("attack_anticipation", 0.05)
			elif dist_to_hero <= DETECT_RANGE:
				facing_left = hero_dx < 0.0
				var chase_dir: float = -1.0 if facing_left else 1.0
				velocity_x = move_toward(velocity_x, chase_dir * (PATROL_SPEED * 1.28), 220.0 * dt)
			else:
				if global_position.x <= PATROL_MIN_X:
					_patrol_dir = 1.0
				elif global_position.x >= PATROL_MAX_X:
					_patrol_dir = -1.0
				facing_left = _patrol_dir < 0.0
				velocity_x = move_toward(velocity_x, _patrol_dir * PATROL_SPEED, 180.0 * dt)

		State.WINDUP:
			velocity_x = move_toward(velocity_x, 0.0, 260.0 * dt)
			_state_t -= dt
			var pulse: float = 0.72 + 0.28 * sin(_state_t * 36.0)
			if skin != null:
				skin.set_telegraph(pulse, Color("#f23c38"))
			if _state_t <= 0.0:
				state = State.SWING
				_state_t = 0.26
				_hit_emitted = false
				var lunge_dir: float = -1.0 if facing_left else 1.0
				velocity_x = lunge_dir * 82.0
				swing_sound_requested.emit()
				if skin != null:
					skin.set_telegraph(0.45, Color("#ffd166"))
				if anim_controller != null:
					anim_controller.force_base_clip("attack_action", 0.02)

		State.SWING:
			velocity_x = move_toward(velocity_x, 0.0, 320.0 * dt)
			_state_t -= dt
			if not _hit_emitted and _state_t <= 0.16:
				_hit_emitted = true
				var fdir: float = -1.0 if facing_left else 1.0
				attack_hit_check.emit(global_position + Vector2(fdir * 26.0, -22.0), fdir, 34.0)
			if _state_t <= 0.0:
				state = State.RECOVER
				_state_t = 0.56
				if skin != null:
					skin.set_telegraph(0.0)
				if anim_controller != null:
					anim_controller.force_base_clip("attack_recovery", 0.05)

		State.RECOVER:
			velocity_x = move_toward(velocity_x, 0.0, 280.0 * dt)
			_state_t -= dt
			if _state_t <= 0.0:
				state = State.PATROL

		State.STAGGER:
			velocity_x = move_toward(velocity_x, 0.0, 290.0 * dt)
			_state_t -= dt
			if _state_t <= 0.0:
				state = State.PATROL

		State.DEFEATED:
			velocity_x = move_toward(velocity_x, 0.0, 220.0 * dt)

	var nx: float = clampf(global_position.x + velocity_x * dt, PATROL_MIN_X - 18.0, PATROL_MAX_X + 20.0)
	var gy: float = _sample_y(nx)
	global_position = Vector2(nx, gy)

	if anim_controller != null:
		anim_controller.set_motion_state(Vector2(velocity_x, 0.0), true, facing_left, false, false)

	var alive: Array[Dictionary] = []
	for sp in _sparks:
		sp["life"] = float(sp["life"]) - dt
		if float(sp["life"]) > 0.0:
			var vel: Vector2 = sp["vel"] as Vector2
			vel.y += 140.0 * dt
			sp["vel"] = vel
			sp["pos"] = (sp["pos"] as Vector2) + vel * dt
			alive.append(sp)
	_sparks = alive
	queue_redraw()


func _draw() -> void:
	if is_alive() and hp < max_hp:
		var bw: float = 18.0
		var ox: float = -9.0
		var oy: float = -54.0
		draw_rect(Rect2(Vector2(ox - 1.0, oy - 1.0), Vector2(bw + 2.0, 4.0)), Color("#120e16"))
		var fill: float = bw * (float(hp) / float(max_hp))
		draw_rect(Rect2(Vector2(ox, oy), Vector2(fill, 2.0)), Color("#e85d52"))

	for sp in _sparks:
		var p: Vector2 = PFGrid.snap_vec2(sp["pos"] as Vector2)
		var a: float = clampf(float(sp["life"]) / float(sp["max_life"]), 0.0, 1.0)
		var c: Color = sp["col"] as Color
		draw_rect(Rect2(p, Vector2(2.0 if a > 0.5 else 1.0, 2.0 if a > 0.5 else 1.0)), Color(c.r, c.g, c.b, a))
