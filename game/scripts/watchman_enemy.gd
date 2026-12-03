class_name WatchmanEnemy
extends Node2D
## Дозорный колокольни — тяжёлый боевой противник (Pixel Forge v4 Unified Hybrid System):
## ЕДИНЫЙ источник анимации, кадров, сокетов и событий — PFAnimationController2D + PFLayeredAnimator2D!
## - ZERO параллельных таймеров спрайтов: художественные кадры watchman.json привязаны к PFPixelPoseClip;
## - Стиль "heavy_watchman" (массивная поступь 10–12 FPS, выраженная масса, глубокий замах с удержанием!);
## - Багровый шлейф булавы привязан к авторитетному сокету item_tip контроллера в любом DisplayMode!

signal defeated(world_pos: Vector2)
signal attack_hit_check(world_pos: Vector2, facing_dir: float, reach_px: float)
signal swing_sound_requested()

enum State { PATROL, WINDUP, SWING, RECOVER, STAGGER, DEFEATED }

const WATCHMAN_MANIFEST_PATH := "res://game/assets/orig/anim/enemies/watchman.json"
const HYBRID_ASSETS = preload("res://game/scripts/hybrid_rig_assets.gd")
const WATCHMAN_ART_MAP := {
	"idle": "idle",
	"start_walk": "walk:0..2",
	"walk": "walk",
	"start_run": "walk:0..2",
	"run": "walk",
	"stop": "idle:0..2",
	"turn": "turn",
	"attack_anticipation": "windup",
	"attack_action": "attack",
	"attack_recovery": "recover",
	"stagger": "block",
	"hurt": "block",
	"death": "death",
}
const WATCHMAN_EVENT_MAP := {
	"step": "footstep",
	"hit": "attack_hit",
}

@export_group("Enemy Settings")
@export var use_art_sprites: bool = true
@export var max_hp: int = 45
@export var patrol_min_x: float = 316.0
@export var patrol_max_x: float = 442.0
@export var facing_left: bool = true
@export var art_manifest_path: String = WATCHMAN_MANIFEST_PATH

const PATROL_SPEED := 34.0
const DETECT_RANGE := 132.0
const ATTACK_RANGE := 52.0

var state: State = State.PATROL
var _hp_fallback: int = 3
var hp: int:
	get:
		if ability_system != null and ability_system.has_attribute("health"):
			return int(roundf(ability_system.get_attribute_value("health", float(max_hp))))
		return _hp_fallback
	set(v):
		_hp_fallback = v
		if ability_system != null and ability_system.has_attribute("health"):
			ability_system.set_attribute_base_value("health", float(v), "direct_set")
var velocity_x: float = 0.0
var art_clips_attached: int = 0

var ability_system: PFAbilitySystemComponent = null
var cue_manager: PFGameplayCueManager = null
var combat_component: PFCombatComponent = null

var anim_controller: PFAnimationController2D = null
var skeleton: PFPixelSkeleton2D = null
var skin: PFPixelSkin2D = null
var animator: PFLayeredAnimator2D = null
var foot_stepper: PFFootStepper2D = null
var drop_shadow: PFDropShadow2D = null
var hit_sparks: PFVfxEmitter2D = null
var ember_vfx: PFVfxEmitter2D = null
var dissolve_ctrl: PFDissolveController = null
var banish_timeline: PFVfxTimeline = null
var weapon_trail: PFMotionTrail2D = null

var _terrain_sampler: Callable = Callable()
var _target_node: Node2D = null
var _state_t: float = 0.0
var _patrol_dir: float = -1.0
var _hit_emitted: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	hp = max_hp
	if has_node("WatchmanSkeleton"):
		_bind_scene_rig()
	else:
		_build_rig_fallback()
	_wire_runtime_rig()
	set_use_art_sprites(use_art_sprites)


func _bind_scene_rig() -> void:
	drop_shadow = get_node_or_null("WatchmanShadow") as PFDropShadow2D
	skeleton = get_node_or_null("WatchmanSkeleton") as PFPixelSkeleton2D
	skin = get_node_or_null("WatchmanSkin") as PFPixelSkin2D
	animator = get_node_or_null("WatchmanAnimator") as PFLayeredAnimator2D
	foot_stepper = get_node_or_null("WatchmanFootIK") as PFFootStepper2D
	anim_controller = get_node_or_null("WatchmanAnimController") as PFAnimationController2D
	hit_sparks = get_node_or_null("WatchmanHitSparks") as PFVfxEmitter2D
	ember_vfx = get_node_or_null("WatchmanEmberAsh") as PFVfxEmitter2D
	dissolve_ctrl = get_node_or_null("WatchmanDissolve") as PFDissolveController
	banish_timeline = get_node_or_null("WatchmanBanishTimeline") as PFVfxTimeline
	weapon_trail = get_node_or_null("WatchmanWeaponTrail") as PFMotionTrail2D
	cue_manager = get_node_or_null("WatchmanCueManager") as PFGameplayCueManager
	ability_system = get_node_or_null("WatchmanAbilitySystem") as PFAbilitySystemComponent
	combat_component = get_node_or_null("WatchmanCombat") as PFCombatComponent
	if skeleton != null:
		skeleton.preview_idle_in_editor = false
	if skin != null and skin.profile != null and skin.profile.part_configs.is_empty():
		HYBRID_ASSETS.apply_watchman_hybrid_parts(skin)


func _wire_runtime_rig() -> void:
	if cue_manager == null:
		cue_manager = PFGameplayCueManager.new()
		cue_manager.name = "WatchmanCueManager"
		add_child(cue_manager)
	if ability_system == null:
		ability_system = PFAbilitySystemComponent.new()
		ability_system.name = "WatchmanAbilitySystem"
		ability_system.simulation_mode = PFAbilitySystemComponent.SimulationMode.PROCESS
		add_child(ability_system)
	if animator != null and not animator.frame_event.is_connected(_on_anim_event):
		animator.frame_event.connect(_on_anim_event)
	if anim_controller != null:
		anim_controller.rebind_components(animator, skeleton, skin, foot_stepper, null, null)
		anim_controller.setup_standard_library("heavy_watchman")
	if animator != null and skeleton != null:
		art_clips_attached = PFSpriteSheetAdapter.attach_manifest_to_animator(
			animator,
			art_manifest_path,
			WATCHMAN_ART_MAP,
			skeleton.profile,
			WATCHMAN_EVENT_MAP
		)
		animator.play_pose("idle", "base", 0.0, false, "ease_out", true)
	if dissolve_ctrl != null and skin != null:
		dissolve_ctrl.bind_target(skin, ember_vfx)
	if weapon_trail != null and skeleton != null and anim_controller != null:
		weapon_trail.bind_skeleton_joint(skeleton, "item_tip")
		weapon_trail.bind_position_provider(
			anim_controller.get_authoritative_socket_world.bind("item_tip"),
			anim_controller.get_authoritative_joint_world.bind("shoulder_n")
		)
	_setup_gameplay_ability_system()


func _setup_gameplay_ability_system() -> void:
	if ability_system == null:
		return
	ability_system.set_owner_actor(self)
	ability_system.set_cue_manager(cue_manager)
	if anim_controller != null:
		ability_system.set_animation_adapter(PFHybridAnimationAdapter.new(anim_controller))
	if cue_manager != null:
		PFStandardAbilityLibrary.register_all_standard_cues(cue_manager)
		cue_manager.bind_presentation_nodes({
			"vfx_parent": self,
			"skin": skin,
			"trail": weapon_trail,
		})
	var defs: Array[PFAttributeDefinition] = PFStandardCombatLibrary.make_combat_actor_attributes(
		float(max_hp), 100.0, 20.0, PATROL_SPEED, 1.0, 0.0, 35.0
	)
	ability_system.attributes.initialize_from_definitions(defs)
	ability_system.tags.add_tag_owned("team.enemy", "watchman_init", "initial", "watchman_init")
	ability_system.tags.add_tag_owned("state.alive", "watchman_init", "initial", "watchman_init")
	ability_system.grant_ability(PFStandardAbilityLibrary.make_watchman_heavy_strike_ability(1.0), 1, "watchman_init")
	_setup_combat_framework()


func _setup_combat_framework() -> void:
	if combat_component == null:
		combat_component = PFCombatComponent.new()
		combat_component.name = "WatchmanCombat"
		combat_component.simulation_mode = PFCombatComponent.CombatSimulationMode.PHYSICS_PROCESS
		add_child(combat_component)
	# Если сцена не содержит PFHurtbox2D (fallback), создаём 4 региональные зоны (§16)!
	if not has_node("HurtboxTorso"):
		_add_regional_hurtbox("HurtboxHead", "head", "body.head", Vector2(0.0, -40.0), Vector2(14.0, 12.0), 1.5, 1.5, 20, true, false, "flesh")
		_add_regional_hurtbox("HurtboxTorso", "torso", "body.torso", Vector2(0.0, -22.0), Vector2(22.0, 24.0), 1.0, 1.0, 10, false, false, "flesh")
		_add_regional_hurtbox("HurtboxArmoredShoulder", "armor_shoulder", "body.armor", Vector2(-8.0, -30.0), Vector2(10.0, 12.0), 0.4, 0.3, 15, false, true, "metal")
		_add_regional_hurtbox("HurtboxExposedBack", "exposed_back", "body.weakpoint", Vector2(10.0, -22.0), Vector2(10.0, 20.0), 1.25, 1.25, 18, true, false, "flesh")
	combat_component.set_ability_system(ability_system)
	combat_component.initialize_combat()
	PFStandardCombatLibrary.install_watchman_combat_kit(combat_component)
	if not combat_component.hit_resolved.is_connected(_on_watchman_combat_hit):
		combat_component.hit_resolved.connect(_on_watchman_combat_hit)


func _add_regional_hurtbox(
	node_name: String, hid: String, region: String, offset: Vector2, sz: Vector2,
	dmg_m: float, poise_m: float, prio: int, weak: bool, armored: bool, mat: String
) -> void:
	var hb := PFHurtbox2D.new()
	hb.name = node_name
	hb.hurtbox_id = hid
	hb.body_region = region
	hb.damage_multiplier = dmg_m
	hb.poise_multiplier = poise_m
	hb.hurtbox_priority = prio
	hb.is_weakpoint = weak
	hb.is_armored = armored
	hb.surface_material = mat
	hb.collision_layer = 2
	hb.collision_mask = 0
	var cs := CollisionShape2D.new()
	var r := RectangleShape2D.new()
	r.size = sz
	cs.shape = r
	cs.position = offset
	hb.add_child(cs)
	add_child(hb)


func _on_watchman_combat_hit(res: PFHitResult) -> void:
	if res == null or res.target != self:
		return
	if not res.is_accepted_hit():
		return
	var kb_dir: float = signf(res.attack_direction.x)
	if absf(kb_dir) < 0.01:
		kb_dir = 1.0 if not facing_left else -1.0
	_handle_damage_presentation_and_state(kb_dir, res.killed_target or hp <= 0)


func _build_rig_fallback() -> void:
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
	HYBRID_ASSETS.apply_watchman_hybrid_parts(skin)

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

	# 3.1 Pixel VFX Studio — искры удара с отскоком от камня, пепел и растворение при изгнании!
	hit_sparks = PFVfxEmitter2D.new()
	hit_sparks.name = "WatchmanHitSparks"
	hit_sparks.preset_name = "hit_sparks"
	hit_sparks.world_space = true
	hit_sparks.editor_preview = false
	hit_sparks.z_index = 4
	add_child(hit_sparks)

	ember_vfx = PFVfxEmitter2D.new()
	ember_vfx.name = "WatchmanEmberAsh"
	ember_vfx.preset_name = "ember_dissolve"
	ember_vfx.world_space = true
	ember_vfx.editor_preview = false
	ember_vfx.z_index = 4
	add_child(ember_vfx)

	dissolve_ctrl = PFDissolveController.new()
	dissolve_ctrl.name = "WatchmanDissolve"
	dissolve_ctrl.edge_color = Color("#7cf0e4")
	dissolve_ctrl.edge_width = 0.16
	dissolve_ctrl.default_duration = 0.92
	add_child(dissolve_ctrl)

	banish_timeline = PFVfxTimeline.new()
	banish_timeline.name = "WatchmanBanishTimeline"
	banish_timeline.auto_create_children = true
	banish_timeline.z_index = 5
	add_child(banish_timeline)
	banish_timeline.emitter_path = banish_timeline.get_path_to(hit_sparks)
	banish_timeline.dissolve_path = banish_timeline.get_path_to(dissolve_ctrl)
	banish_timeline.load_preset("boss_banish_combo")

	# 3.3 Advanced Trails 2D — багровый шлейф тяжёлой булавы, привязанный к единому контроллеру!
	weapon_trail = PFMotionTrail2D.new()
	weapon_trail.name = "WatchmanWeaponTrail"
	weapon_trail.preset_name = "crimson_blood_echo"
	weapon_trail.emitting = false
	weapon_trail.width_start_px = 6.0
	weapon_trail.width_end_px = 1.0
	weapon_trail.point_lifetime = 0.22
	weapon_trail.z_index = 2
	add_child(weapon_trail)


## Привязывает Дозорного (уже размещённого на сцене комнаты в редакторе!) к полу и цели без сброса его позиции и патруля.
func bind_runtime(terrain_cb: Callable, target: Node2D) -> void:
	setup(terrain_cb, target, global_position.x, patrol_min_x, patrol_max_x)


func setup(terrain_cb: Callable, target: Node2D, spawn_x: float, min_x: float = 316.0, max_x: float = 442.0) -> void:
	_terrain_sampler = terrain_cb
	_target_node = target
	patrol_min_x = min_x
	patrol_max_x = max_x
	hp = max_hp
	state = State.PATROL
	facing_left = true
	var gy: float = _sample_y(spawn_x)
	global_position = Vector2(spawn_x, gy)
	if foot_stepper != null:
		foot_stepper.set_ground_sampler(terrain_cb)
	if hit_sparks != null:
		hit_sparks.set_ground_sampler(terrain_cb)
	if dissolve_ctrl != null:
		dissolve_ctrl.reset_dissolve()
	if weapon_trail != null:
		weapon_trail.set_emitting(false)
		weapon_trail.clear_trail()
	if skin != null:
		skin.set_telegraph(0.0)
		skin.set_flash(0.0)
	if anim_controller != null:
		anim_controller.auto_locomotion_enabled = true
		anim_controller.set_motion_state(Vector2.ZERO, true, true, false, false)
		anim_controller.force_base_clip("idle", 0.0)
		anim_controller.notify_teleport()
		anim_controller.step_pipeline(0.016)


func set_display_mode(mode: PFAnimationController2D.DisplayMode) -> void:
	var want_art: bool = (mode == PFAnimationController2D.DisplayMode.FULL_SPRITE) and art_clips_attached > 0
	use_art_sprites = want_art
	if anim_controller != null:
		var eff_mode: PFAnimationController2D.DisplayMode = mode
		if mode == PFAnimationController2D.DisplayMode.FULL_SPRITE and art_clips_attached <= 0:
			eff_mode = PFAnimationController2D.DisplayMode.PROCEDURAL
		anim_controller.set_display_mode(eff_mode)
		anim_controller.step_pipeline(0.001)


func set_use_art_sprites(enabled: bool) -> void:
	set_display_mode(
		PFAnimationController2D.DisplayMode.FULL_SPRITE if enabled else PFAnimationController2D.DisplayMode.PROCEDURAL
	)


func _on_anim_event(_layer: String, _clip: String, _frame: int, ev: String) -> void:
	if ev == "attack_hit" and state == State.SWING and not _hit_emitted:
		_emit_swing_hit()


func _emit_swing_hit() -> void:
	if _hit_emitted:
		return
	_hit_emitted = true
	var fdir: float = -1.0 if facing_left else 1.0
	var impact_p: Vector2 = anim_controller.get_authoritative_socket_world("item_tip") if anim_controller != null else (global_position + Vector2(fdir * 26.0, -22.0))
	attack_hit_check.emit(impact_p, fdir, 34.0)


func _sample_y(wx: float) -> float:
	if not _terrain_sampler.is_valid():
		return 222.0
	var r: Variant = _terrain_sampler.call(wx)
	if r is Dictionary:
		return float((r as Dictionary).get("y", 222.0))
	return float(r)


func is_alive() -> bool:
	return state != State.DEFEATED


func take_hit(from_x: float, damage: int = 15) -> bool:
	if state == State.DEFEATED or (ability_system != null and ability_system.has_tag("state.dead")):
		return false
	var kb_dir: float = 1.0 if global_position.x >= from_x else -1.0
	if combat_component != null and ability_system != null:
		var req := PFHitRequest.new()
		req.target_entity = self
		req.target_entity_id = get_instance_id()
		req.target_asc = ability_system
		req.target_combat = combat_component
		var cand := PFHitCandidate.new()
		cand.target_entity = self
		cand.target_entity_id = get_instance_id()
		cand.contact_position = global_position + Vector2(0.0, -24.0)
		cand.attack_direction = Vector2(kb_dir, 0.0)
		cand.contact_normal = Vector2(-kb_dir, 0.0)
		req.candidate = cand
		req.damage_profile = PFDamageProfile.make("dmg_watchman_direct", float(damage), "damage.resonance", 20.0, 20.0, 78.0)
		req.damage_profile.source_scaling_factor = 0.0
		req.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
		req.combat_context = PFCombatContext.make(null, null, null, null, 0, 0)
		req.combat_context.defender = self
		req.combat_context.target_asc = ability_system
		req.combat_context.target_combat = combat_component
		req.combat_context.contact_position = cand.contact_position
		req.combat_context.attack_direction = cand.attack_direction
		PFHitResolver.resolve_hit(req)
		return true
	hp = maxi(0, hp - damage)
	_handle_damage_presentation_and_state(kb_dir, hp <= 0)
	return true


func _handle_damage_presentation_and_state(kb_dir: float, is_dead: bool) -> void:
	if state == State.DEFEATED:
		return
	velocity_x = kb_dir * 78.0
	if hit_sparks != null and not is_dead:
		hit_sparks.emit_burst(14, global_position + Vector2(0.0, -24.0), Vector2(kb_dir, -0.45))

	var mgr: PFJuiceManager = PFJuiceManager.find(get_tree())
	if mgr != null:
		mgr.play_preset("boss_finisher" if is_dead else "heavy_crit", skin, Vector2(kb_dir, 0.0))

	if is_dead:
		state = State.DEFEATED
		_state_t = 0.0
		if combat_component != null:
			combat_component.interrupt_attack(0, "watchman_defeated")
		if skin != null:
			skin.set_telegraph(0.0)
		if weapon_trail != null:
			weapon_trail.set_emitting(false)
		if anim_controller != null:
			anim_controller.auto_locomotion_enabled = false
			anim_controller.force_base_clip("death", 0.05)
		if banish_timeline != null:
			banish_timeline.play(global_position, kb_dir)
		defeated.emit(global_position)
	else:
		# Уважаем hyper_armor активной атаки Дозорного (не сбиваем замах, если в GAS активен state.hyper_armor!)
		var has_ha: bool = ability_system != null and ability_system.has_tag("state.hyper_armor")
		if not has_ha:
			if combat_component != null:
				combat_component.interrupt_attack(0, "watchman_staggered")
			state = State.STAGGER
			_state_t = 0.30
			if skin != null:
				skin.set_telegraph(0.0)
			if weapon_trail != null:
				weapon_trail.set_emitting(false)
			if anim_controller != null:
				anim_controller.auto_locomotion_enabled = false
				anim_controller.force_base_clip("stagger", 0.03)
				anim_controller.trigger_additive("add_hurt_flinch", 0.9)


func force_telegraph_pose() -> void:
	if state == State.DEFEATED:
		return
	state = State.WINDUP
	_state_t = 0.42
	_hit_emitted = false
	if skin != null:
		skin.set_telegraph(1.0, Color("#f23c38"))
	if anim_controller != null:
		anim_controller.auto_locomotion_enabled = false
		anim_controller.force_base_clip("attack_anticipation", 0.04)


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return

	var dist_to_hero: float = 999.0
	var hero_dx: float = -100.0
	if _target_node != null and is_instance_valid(_target_node):
		hero_dx = _target_node.global_position.x - global_position.x
		dist_to_hero = absf(hero_dx)

	var cur_patrol_spd: float = ability_system.get_attribute_value("movement_speed", PATROL_SPEED) if ability_system != null else PATROL_SPEED
	var is_stunned_gas: bool = ability_system != null and (ability_system.has_tag("state.stunned") or ability_system.has_tag("state.staggered"))
	if combat_component != null:
		combat_component.set_facing_direction(Vector2(-1.0 if facing_left else 1.0, 0.0))

	match state:
		State.PATROL:
			if anim_controller != null:
				anim_controller.auto_locomotion_enabled = true
			if skin != null:
				skin.set_telegraph(0.0)
			if is_stunned_gas:
				velocity_x = move_toward(velocity_x, 0.0, 260.0 * dt)
			elif dist_to_hero <= ATTACK_RANGE and (combat_component == null or combat_component.can_start_attack("watchman_mace_sweep").success):
				facing_left = hero_dx < 0.0
				if combat_component != null:
					combat_component.set_facing_direction(Vector2(-1.0 if facing_left else 1.0, 0.0))
					# Единый боевой конвейер v5.1.1 (§62): урон Дозорного идёт строго через PFCombatComponent -> PFHitResolver!
					combat_component.try_start_attack("watchman_mace_sweep")
				state = State.WINDUP
				_state_t = 0.42
				_hit_emitted = false
				velocity_x = 0.0
				if anim_controller != null:
					anim_controller.auto_locomotion_enabled = false
					anim_controller.force_base_clip("attack_anticipation", 0.05)
			elif dist_to_hero <= DETECT_RANGE:
				facing_left = hero_dx < 0.0
				var chase_dir: float = -1.0 if facing_left else 1.0
				velocity_x = move_toward(velocity_x, chase_dir * (cur_patrol_spd * 1.28), 220.0 * dt)
			else:
				if global_position.x <= patrol_min_x:
					_patrol_dir = 1.0
				elif global_position.x >= patrol_max_x:
					_patrol_dir = -1.0
				facing_left = _patrol_dir < 0.0
				velocity_x = move_toward(velocity_x, _patrol_dir * cur_patrol_spd, 180.0 * dt)

		State.WINDUP:
			velocity_x = move_toward(velocity_x, 0.0, 260.0 * dt)
			_state_t -= dt
			var pulse: float = 0.72 + 0.28 * sin(_state_t * 36.0)
			if skin != null:
				skin.set_telegraph(pulse, Color("#f23c38"))
			if _state_t <= 0.0:
				state = State.SWING
				_state_t = 0.34
				_hit_emitted = false
				var lunge_dir: float = -1.0 if facing_left else 1.0
				velocity_x = lunge_dir * 82.0
				swing_sound_requested.emit()
				if weapon_trail != null:
					weapon_trail.set_emitting(true)
				if skin != null:
					skin.set_telegraph(0.45, Color("#ffd166"))
				if anim_controller != null:
					anim_controller.force_base_clip("attack_action", 0.02)

		State.SWING:
			velocity_x = move_toward(velocity_x, 0.0, 320.0 * dt)
			_state_t -= dt
			if not _hit_emitted and _state_t <= 0.22:
				_emit_swing_hit()
			if _state_t <= 0.0:
				state = State.RECOVER
				_state_t = 0.56
				if weapon_trail != null:
					weapon_trail.set_emitting(false)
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

	var nx: float = clampf(global_position.x + velocity_x * dt, patrol_min_x - 8.0, patrol_max_x + 8.0)
	var gy: float = _sample_y(nx)
	global_position = Vector2(nx, gy)

	if anim_controller != null:
		anim_controller.set_motion_state(Vector2(velocity_x, 0.0), true, facing_left, false, false)

	if drop_shadow != null and dissolve_ctrl != null:
		drop_shadow.modulate.a = clampf(1.0 - dissolve_ctrl.dissolve_amount, 0.0, 1.0)
	queue_redraw()


func _draw() -> void:
	if is_alive() and hp < max_hp:
		var bw: float = 18.0
		var ox: float = -9.0
		var oy: float = -54.0
		draw_rect(Rect2(Vector2(ox - 1.0, oy - 1.0), Vector2(bw + 2.0, 4.0)), Color("#120e16"))
		var fill: float = bw * (float(hp) / float(max_hp))
		draw_rect(Rect2(Vector2(ox, oy), Vector2(fill, 2.0)), Color("#e85d52"))
