class_name WatchmanEnemy
extends Node2D
## Дозорный колокольни — боевой противник Зала Восьмого Звона:
## - Полный Pixel Skinning System (PFPixelSkeleton2D + PFPixelSkin2D, профиль cathedral_watchman);
## - PFLayeredAnimator2D с 5 боевыми клипами (patrol, windup, swing, recover, stagger);
## - Чёткий красный телеграф замаха (set_telegraph), золотая дуга смаза, нативная вспышка попадания и отдача.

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

var skeleton: PFPixelSkeleton2D = null
var skin: PFPixelSkin2D = null
var animator: PFLayeredAnimator2D = null
var drop_shadow: PFDropShadow2D = null

var _terrain_sampler: Callable = Callable()
var _target_node: Node2D = null
var _state_t: float = 0.0
var _patrol_dir: float = -1.0
var _current_clip: String = ""
var _hit_emitted: bool = false
var _sparks: Array[Dictionary] = []


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_build_rig()
	_build_clips()
	_play_clip("idle", 0.0)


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
	skeleton.pose_smooth_speed = 16.0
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
	animator.add_pose_layer("base", 0, PFPixelPose.MASK_ALL)


func _build_clips() -> void:
	var c_idle := PFPixelPoseClip.new()
	c_idle.clip_name = "idle"
	c_idle.duration = 2.2
	c_idle.loop = true
	for i in 7:
		var u: float = float(i) / 6.0
		var p: PFPixelPose = PFPixelPose.preset_idle(u * TAU)
		p.lean_deg += 2.0
		p.item_angle_deg = 22.0 + sin(u * TAU) * 3.0
		c_idle.add_keyframe(u, p)
	animator.register_pose_clip(c_idle)

	var c_walk := PFPixelPoseClip.new()
	c_walk.clip_name = "walk"
	c_walk.duration = 0.84
	c_walk.loop = true
	for i in 9:
		var u: float = float(i) / 8.0
		var p: PFPixelPose = PFPixelPose.preset_run(u)
		p.lean_deg *= 0.55
		p.crouch *= 0.65
		p.leg_near.x *= 0.62
		p.leg_far.x *= 0.62
		p.arm_near = Vector2(8.0 - sin(u * TAU) * 14.0, 28.0)
		p.item_angle_deg = 26.0 - sin(u * TAU) * 10.0
		c_walk.add_keyframe(u, p)
	animator.register_pose_clip(c_walk)

	var c_wind := PFPixelPoseClip.new()
	c_wind.clip_name = "windup"
	c_wind.duration = 0.48
	c_wind.loop = false
	var p_w0: PFPixelPose = PFPixelPose.preset_attack(0.05)
	var p_w1: PFPixelPose = PFPixelPose.preset_attack(0.23)
	p_w1.lean_deg = -18.0
	p_w1.arm_near = Vector2(162.0, 36.0)
	p_w1.item_angle_deg = 224.0
	c_wind.add_keyframe(0.0, p_w0)
	c_wind.add_keyframe(1.0, p_w1, "ease_out")
	animator.register_pose_clip(c_wind)

	var c_swing := PFPixelPoseClip.new()
	c_swing.clip_name = "swing"
	c_swing.duration = 0.28
	c_swing.loop = false
	c_swing.add_keyframe(0.0, PFPixelPose.preset_attack(0.24))
	c_swing.add_keyframe(0.48, PFPixelPose.preset_attack(0.38))
	c_swing.add_keyframe(1.0, PFPixelPose.preset_attack(0.62))
	animator.register_pose_clip(c_swing)

	var c_rec := PFPixelPoseClip.new()
	c_rec.clip_name = "recover"
	c_rec.duration = 0.55
	c_rec.loop = false
	c_rec.add_keyframe(0.0, PFPixelPose.preset_attack(0.64))
	c_rec.add_keyframe(1.0, PFPixelPose.preset_idle(0.0), "ease_in_out")
	animator.register_pose_clip(c_rec)

	var c_stag := PFPixelPoseClip.new()
	c_stag.clip_name = "stagger"
	c_stag.duration = 0.28
	c_stag.loop = false
	var ps := PFPixelPose.preset_idle(0.0)
	ps.lean_deg = -20.0
	ps.crouch = 2.8
	ps.head_deg = 16.0
	ps.arm_near = Vector2(-28.0, 42.0)
	ps.arm_far = Vector2(-12.0, 38.0)
	ps.item_angle_deg = -10.0
	c_stag.add_keyframe(0.0, ps)
	c_stag.add_keyframe(1.0, PFPixelPose.preset_idle(0.0), "ease_out")
	animator.register_pose_clip(c_stag)

	var c_down := PFPixelPoseClip.new()
	c_down.clip_name = "down"
	c_down.duration = 0.45
	c_down.loop = false
	var pd := PFPixelPose.preset_idle(0.0)
	pd.crouch = 11.5
	pd.lean_deg = 32.0
	pd.head_deg = -26.0
	pd.leg_near = Vector3(52.0, 110.0, 0.0)
	pd.leg_far = Vector3(-18.0, 95.0, 0.0)
	pd.arm_near = Vector2(36.0, 18.0)
	pd.arm_far = Vector2(54.0, 22.0)
	pd.item_angle_deg = 82.0
	pd.leg_ik_weight = 0.0
	c_down.add_keyframe(0.0, ps)
	c_down.add_keyframe(1.0, pd, "ease_out")
	animator.register_pose_clip(c_down)


func setup(terrain_cb: Callable, target: Node2D, spawn_x: float) -> void:
	_terrain_sampler = terrain_cb
	_target_node = target
	hp = max_hp
	state = State.PATROL
	facing_left = true
	var gy: float = float(_terrain_sampler.call(spawn_x)) if _terrain_sampler.is_valid() else 222.0
	global_position = Vector2(spawn_x, gy)
	if skin != null:
		skin.set_facing_left(true)
		skin.set_telegraph(0.0)
		skin.set_flash(0.0)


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
		_play_clip("down", 0.06)
		defeated.emit(global_position)
	else:
		state = State.STAGGER
		_state_t = 0.28
		if skin != null:
			skin.set_telegraph(0.0)
		_play_clip("stagger", 0.03)
	return true


func force_telegraph_pose() -> void:
	if state == State.DEFEATED:
		return
	state = State.WINDUP
	_state_t = 0.48
	_hit_emitted = false
	if skin != null:
		skin.set_telegraph(1.0, Color("#f23c38"))
	_play_clip("windup", 0.04)


func _play_clip(nm: String, fade: float = 0.08) -> void:
	if nm == _current_clip:
		return
	_current_clip = nm
	if animator != null:
		animator.play_pose(nm, "base", fade)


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
			if skin != null:
				skin.set_telegraph(0.0)
			if dist_to_hero <= ATTACK_RANGE:
				facing_left = hero_dx < 0.0
				state = State.WINDUP
				_state_t = 0.48
				_hit_emitted = false
				velocity_x = 0.0
				_play_clip("windup", 0.05)
			elif dist_to_hero <= DETECT_RANGE:
				facing_left = hero_dx < 0.0
				var chase_dir: float = -1.0 if facing_left else 1.0
				velocity_x = move_toward(velocity_x, chase_dir * (PATROL_SPEED * 1.28), 220.0 * dt)
				_play_clip("walk", 0.08)
			else:
				if global_position.x <= PATROL_MIN_X:
					_patrol_dir = 1.0
				elif global_position.x >= PATROL_MAX_X:
					_patrol_dir = -1.0
				facing_left = _patrol_dir < 0.0
				velocity_x = move_toward(velocity_x, _patrol_dir * PATROL_SPEED, 180.0 * dt)
				_play_clip("walk", 0.09)

		State.WINDUP:
			velocity_x = move_toward(velocity_x, 0.0, 260.0 * dt)
			_state_t -= dt
			var pulse: float = 0.72 + 0.28 * sin(_state_t * 36.0)
			if skin != null:
				skin.set_telegraph(pulse, Color("#f23c38"))
			if _state_t <= 0.0:
				state = State.SWING
				_state_t = 0.28
				_hit_emitted = false
				var lunge_dir: float = -1.0 if facing_left else 1.0
				velocity_x = lunge_dir * 82.0
				swing_sound_requested.emit()
				if skin != null:
					skin.set_telegraph(0.45, Color("#ffd166"))
				_play_clip("swing", 0.02)

		State.SWING:
			velocity_x = move_toward(velocity_x, 0.0, 320.0 * dt)
			_state_t -= dt
			if not _hit_emitted and _state_t <= 0.16:
				_hit_emitted = true
				var fdir: float = -1.0 if facing_left else 1.0
				attack_hit_check.emit(global_position + Vector2(fdir * 26.0, -22.0), fdir, 34.0)
			if _state_t <= 0.0:
				state = State.RECOVER
				_state_t = 0.58
				if skin != null:
					skin.set_telegraph(0.0)
				_play_clip("recover", 0.06)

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
	var gy: float = float(_terrain_sampler.call(nx)) if _terrain_sampler.is_valid() else 222.0
	global_position = Vector2(nx, gy)

	if skin != null:
		skin.set_facing_left(facing_left)

	# Обновление искр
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
	# Миниатюрная лаконичная полоска стойкости только во время боя (после первого удара)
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
