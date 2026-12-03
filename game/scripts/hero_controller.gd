class_name HeroController
extends Node2D
## Герой шоукейса «Ниже звона» — Мира, Настройщик колоколов (Pixel Forge v4 Unified Hybrid System):
## ЕДИНЫЙ источник анимации, кадров, сокетов и событий — PFAnimationController2D + PFLayeredAnimator2D!
## - ZERO параллельных таймеров спрайтов: художественные кадры mira.json живут внутри PFPixelPoseClip (PFSpriteFrameMeta);
## - Режим FULL_SPRITE использует авторитетные кадры, сокеты (item_tip/feet) и события прямо из микшера (без фейкового IK);
## - Режимы HYBRID_PARTS и PROCEDURAL используют Contact IK, 7-state Foot Locking, Pelvis CSP и Heel/Toe Pivot;
## - Шлейф камертона, вспышки и отпечатки стоп привязаны к авторитетным сокетам PFAnimationController2D!

signal strike_impact(world_pos: Vector2, facing_dir: float, reach_px: float)
signal step_sound_requested(heavy: bool)
signal dash_sound_requested()
signal swing_sound_requested()
signal hp_changed(hp: int, max_hp: int)
signal stamina_depleted_feedback()

const WALK_SPEED := 46.0
const RUN_SPEED := 86.0
const RUN_ACCEL := 580.0
const RUN_DECEL := 740.0
const GRAVITY := 580.0
const JUMP_VEL := -228.0
const DASH_SPEED := 224.0
const DASH_DUR := 0.16
const DASH_COOLDOWN := 0.42
const COYOTE_TIME := 0.10
const JUMP_BUFFER := 0.10

const MIRA_MANIFEST_PATH := "res://game/assets/orig/anim/mira/mira.json"
const HYBRID_ASSETS = preload("res://game/scripts/hybrid_rig_assets.gd")
const MIRA_ART_MAP := {
	"idle": "idle",
	"start_walk": "run:0..2",
	"walk": "run",
	"start_run": "run:0..2",
	"run": "run",
	"stop": "run_stop",
	"turn": "turn",
	"crouch": "land_hard:2",
	"jump_takeoff": "jump:0",
	"jump_rise": "jump:1..2",
	"jump_apex": "jump:3",
	"fall": "fall",
	"soft_landing": "land",
	"heavy_landing": "land_hard",
	"dash": "dash",
	"dash_recovery": "run_stop:1..3",
	"strike": "attack",
	"strike_air": "attack_air",
	"interaction": "interact",
	"hurt": "land_hard:0..1",
	"death": "death",
}
const MIRA_EVENT_MAP := {
	"step": "footstep",
	"hit_on": "strike_hit",
	"heavy_landing:land": "heavy_land",
	"soft_landing:land": "land_contact",
	"dash": "dash_burst",
}

@export_group("Character Settings")
@export var use_art_sprites: bool = true
@export var max_hp: int = 3
@export var facing_left: bool = false
@export var bounds_min_x: float = 22.0
@export var bounds_max_x: float = 696.0
@export var art_manifest_path: String = MIRA_MANIFEST_PATH

var velocity: Vector2 = Vector2.ZERO
var on_floor: bool = true
var crouching: bool = false
var allow_hero_death: bool = false
var art_clips_attached: int = 0

var ability_system: PFAbilitySystemComponent = null
var cue_manager: PFGameplayCueManager = null
var combat_component: PFCombatComponent = null
var hurtbox: PFHurtbox2D = null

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

# AI/QA override controls
var input_override_active: bool = false
var override_move_x: float = 0.0
var override_walk_only: bool = false
var override_crouch: bool = false
var override_jump: bool = false
var override_attack: bool = false
var override_dash: bool = false

var anim_controller: PFAnimationController2D = null
var skeleton: PFPixelSkeleton2D = null
var skin: PFPixelSkin2D = null
var animator: PFLayeredAnimator2D = null
var foot_stepper: PFFootStepper2D = null
var head_look: PFHeadLook2D = null
var proc_rig: PFProceduralRig2D = null
var drop_shadow: PFDropShadow2D = null
var dust_vfx: PFVfxEmitter2D = null
var impact_vfx: PFVfxEmitter2D = null
var dash_afterimage: PFAfterimageEmitter2D = null
var weapon_trail: PFMotionTrail2D = null
var footprint_emitter: PFFootprintEmitter2D = null

var _terrain_sampler: Callable = Callable()
var _look_target_provider: Callable = Callable()
var _prev_light_down: bool = false
var _prev_heavy_down: bool = false
var _prev_parry_down: bool = false
var _prev_dash_down: bool = false
var _prev_interact_down: bool = false
var _coyote_t: float = 0.0
var _jump_buf_t: float = 0.0
var _dash_t_val: float = 0.0
var _active_dash_activation_id: int = 0
var _dash_t: float:
	get:
		return _dash_t_val
	set(v):
		_dash_t_val = maxf(0.0, v)
		if _dash_t_val <= 0.0001:
			_active_dash_activation_id = 0
			if ability_system != null:
				ability_system.cancel_abilities_with_tags(PackedStringArray(["ability.dash"]), "dash_ended")
var _attack_cd: float:
	get:
		return float(ability_system.get_cooldown_info("cooldown.attack").get("remaining", 0.0)) if ability_system != null else 0.0
	set(v):
		if ability_system == null:
			return
		if v <= 0.0001:
			ability_system.reset_cooldown("cooldown.attack")
		else:
			_apply_gas_tag_effect("ge_hero_attack_cd", "cooldown.attack", v)
var _dash_cd: float:
	get:
		return float(ability_system.get_cooldown_info("cooldown.dash").get("remaining", 0.0)) if ability_system != null else 0.0
	set(v):
		if ability_system == null:
			return
		if v <= 0.0001:
			ability_system.reset_cooldown("cooldown.dash")
			ability_system.reset_cooldown("cooldown.dash.group")
		else:
			_apply_gas_tag_effect("ge_hero_dash_cd", "cooldown.dash", v)
var _invuln_t: float:
	get:
		if ability_system == null:
			return 0.0
		for ae in ability_system.get_active_effects():
			if ae.effect_id == "ge_hero_invuln":
				return ae.remaining_duration
		return 0.0
	set(v):
		if ability_system == null:
			return
		if v <= 0.0001:
			ability_system.remove_effects_with_tags(PackedStringArray(["state.invulnerable"]), "manual_clear")
		else:
			_apply_gas_tag_effect("ge_hero_invuln", "state.invulnerable", v)
var _active_attack_instance_id: int = 0
var _last_attack_logical_segment: Dictionary = {}
var _last_attack_visual_segment: Dictionary = {}
var _last_attack_event_info: Dictionary = {}
var _weapon_trail_t: float = 0.0
var _was_on_floor: bool = true
var _step_alt_near: bool = true


func _ready() -> void:
	PFGrid.apply_nearest(self)
	hp = max_hp
	if has_node("HeroSkeleton"):
		_bind_scene_rig()
	else:
		_build_rig_fallback()
	_wire_runtime_rig()
	set_use_art_sprites(use_art_sprites)


func _bind_scene_rig() -> void:
	drop_shadow = get_node_or_null("HeroShadow") as PFDropShadow2D
	skeleton = get_node_or_null("HeroSkeleton") as PFPixelSkeleton2D
	skin = get_node_or_null("HeroSkin") as PFPixelSkin2D
	animator = get_node_or_null("HeroAnimator") as PFLayeredAnimator2D
	foot_stepper = get_node_or_null("HeroFootIK") as PFFootStepper2D
	head_look = get_node_or_null("HeroHeadLook") as PFHeadLook2D
	proc_rig = get_node_or_null("HeroProcedural") as PFProceduralRig2D
	anim_controller = get_node_or_null("HeroAnimController") as PFAnimationController2D
	dust_vfx = get_node_or_null("HeroDustVfx") as PFVfxEmitter2D
	impact_vfx = get_node_or_null("HeroStrikeFlashVfx") as PFVfxEmitter2D
	dash_afterimage = get_node_or_null("HeroDashAfterimage") as PFAfterimageEmitter2D
	weapon_trail = get_node_or_null("HeroWeaponTrail") as PFMotionTrail2D
	footprint_emitter = get_node_or_null("HeroFootprints") as PFFootprintEmitter2D
	cue_manager = get_node_or_null("HeroCueManager") as PFGameplayCueManager
	ability_system = get_node_or_null("HeroAbilitySystem") as PFAbilitySystemComponent
	combat_component = get_node_or_null("HeroCombat") as PFCombatComponent
	hurtbox = get_node_or_null("HeroHurtbox") as PFHurtbox2D
	if skeleton != null:
		skeleton.preview_idle_in_editor = false
	if skin != null and skin.profile != null and skin.profile.part_configs.is_empty():
		HYBRID_ASSETS.apply_mira_hybrid_parts(skin)


func _wire_runtime_rig() -> void:
	if cue_manager == null:
		cue_manager = PFGameplayCueManager.new()
		cue_manager.name = "HeroCueManager"
		cue_manager.is_local_player = true
		add_child(cue_manager)
	if ability_system == null:
		ability_system = PFAbilitySystemComponent.new()
		ability_system.name = "HeroAbilitySystem"
		ability_system.simulation_mode = PFAbilitySystemComponent.SimulationMode.PROCESS
		ability_system.auto_handle_death = allow_hero_death
		ability_system.is_local_player = true
		add_child(ability_system)

	if anim_controller != null:
		anim_controller.rebind_components(animator, skeleton, skin, foot_stepper, head_look, proc_rig)
		anim_controller.setup_standard_library("agile_tuner")
		if not anim_controller.step_confirmed.is_connected(_on_step_confirmed):
			anim_controller.step_confirmed.connect(_on_step_confirmed)
		if not anim_controller.clip_finished.is_connected(_on_controller_clip_finished):
			anim_controller.clip_finished.connect(_on_controller_clip_finished)
		if not anim_controller.clip_interrupted.is_connected(_on_controller_clip_interrupted):
			anim_controller.clip_interrupted.connect(_on_controller_clip_interrupted)
		if not anim_controller.animation_event.is_connected(_on_controller_anim_event):
			anim_controller.animation_event.connect(_on_controller_anim_event)

	if animator != null and skeleton != null:
		art_clips_attached = PFSpriteSheetAdapter.attach_manifest_to_animator(
			animator,
			art_manifest_path,
			MIRA_ART_MAP,
			skeleton.profile,
			MIRA_EVENT_MAP
		)
		animator.play_pose("idle", "base", 0.0, false, "ease_out", true)

	if dash_afterimage != null and skin != null:
		dash_afterimage.bind_target(skin)

	if weapon_trail != null and skeleton != null and anim_controller != null:
		# Визуальный шлейф камертона привязан СТРОГО к Rendered Pose (Visual Sockets), а хитбокс — к Logical Pose!
		weapon_trail.bind_skeleton_joint(skeleton, "item_tip")
		weapon_trail.bind_position_provider(
			anim_controller.get_visual_socket_world.bind("item_tip"),
			anim_controller.get_visual_joint_world.bind("shoulder_n")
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
			"afterimage": dash_afterimage,
		})
	var defs: Array[PFAttributeDefinition] = PFStandardCombatLibrary.make_combat_actor_attributes(
		float(max_hp), 100.0, 50.0, RUN_SPEED, 15.0, 2.0, 30.0
	)
	if not allow_hero_death:
		for d_attr in defs:
			if d_attr != null and d_attr.attribute_id == "health":
				d_attr.min_value = 1.0
				break
	ability_system.attributes.initialize_from_definitions(defs)
	ability_system.tags.add_tag_owned("team.player", "hero_init", "initial", "hero_init")
	ability_system.tags.add_tag_owned("state.alive", "hero_init", "initial", "hero_init")
	for ab in PFStandardAbilityLibrary.make_all_standard_abilities():
		ability_system.grant_ability(ab, 1, "hero_init")
	ability_system.movement_handler = Callable(self, "_on_gas_movement_action")
	if not ability_system.attributes.attribute_changed.is_connected(_on_gas_attribute_changed):
		ability_system.attributes.attribute_changed.connect(_on_gas_attribute_changed)
	_setup_combat_framework()


func _setup_combat_framework() -> void:
	if hurtbox == null:
		hurtbox = PFHurtbox2D.new()
		hurtbox.name = "HeroHurtbox"
		hurtbox.hurtbox_id = "torso"
		hurtbox.body_region = "body.torso"
		hurtbox.collision_layer = 16
		hurtbox.collision_mask = 0
		hurtbox.surface_material = "flesh"
		var hcs := CollisionShape2D.new()
		var hrect := RectangleShape2D.new()
		hrect.size = Vector2(14.0, 34.0)
		hcs.shape = hrect
		hcs.position = Vector2(0.0, -18.0)
		hurtbox.add_child(hcs)
		add_child(hurtbox)
	if combat_component == null:
		combat_component = PFCombatComponent.new()
		combat_component.name = "HeroCombat"
		combat_component.simulation_mode = PFCombatComponent.CombatSimulationMode.PHYSICS_PROCESS
		add_child(combat_component)
	combat_component.set_ability_system(ability_system)
	combat_component.initialize_combat()
	combat_component.register_hurtbox(hurtbox)
	PFStandardCombatLibrary.install_mira_combat_kit(combat_component)
	if not combat_component.attack_started.is_connected(_on_combat_attack_started):
		combat_component.attack_started.connect(_on_combat_attack_started)
	if not combat_component.attack_ended.is_connected(_on_combat_attack_ended):
		combat_component.attack_ended.connect(_on_combat_attack_ended)
	if not combat_component.hit_resolved.is_connected(_on_combat_hit_resolved):
		combat_component.hit_resolved.connect(_on_combat_hit_resolved)


func _on_combat_attack_started(atk: PFAttackInstance) -> void:
	if atk == null:
		return
	_active_attack_instance_id = atk.animation_playback_instance_id
	_weapon_trail_t = atk.definition.startup_duration + atk.definition.active_duration + 0.06 if atk.definition != null else 0.24
	if weapon_trail != null:
		weapon_trail.clear_trail()
		if atk.definition != null:
			weapon_trail.color_start = atk.definition.trail_color
			weapon_trail.color_mid = atk.definition.trail_color.darkened(0.22)
		weapon_trail.set_emitting(true)
	if anim_controller != null and _active_attack_instance_id > 0:
		anim_controller.set_procedural_override(1.0, 0.35, 0.85, _active_attack_instance_id)
	swing_sound_requested.emit()


func _on_combat_attack_ended(atk: PFAttackInstance, _reason: String) -> void:
	if atk != null and atk.animation_playback_instance_id > 0 and anim_controller != null:
		anim_controller.clear_procedural_override(atk.animation_playback_instance_id)
	if combat_component == null or combat_component.get_active_attacks().is_empty():
		_active_attack_instance_id = 0
		_weapon_trail_t = 0.0
		if weapon_trail != null:
			weapon_trail.set_emitting(false)


func _on_combat_hit_resolved(res: PFHitResult) -> void:
	if res == null:
		return
	if res.target == self and res.is_accepted_hit():
		if not allow_hero_death and ability_system != null and ability_system.get_attribute_value("health") < 1.0:
			ability_system.set_attribute_base_value("health", 1.0, "showcase_floor")
		var kb: Vector2 = res.knockback_vector
		if kb.length() > 1.0:
			velocity = Vector2(kb.x, minf(-65.0, kb.y))
			on_floor = false
		if proc_rig != null:
			proc_rig.trigger_bump(Vector2(signf(kb.x), -0.4), 1.3)
		var mgr: PFJuiceManager = PFJuiceManager.find(get_tree())
		if mgr != null:
			mgr.play_preset("light_hit", skin, Vector2(signf(kb.x), 0.0))
		hp_changed.emit(hp, max_hp)
	elif res.source == self and res.is_accepted_hit():
		var tip_vis: Vector2 = res.contact_position
		if anim_controller != null:
			tip_vis = anim_controller.get_visual_socket_world("item_tip")
		if impact_vfx != null:
			impact_vfx.emit_burst(6 if not res.critical_hit else 12, tip_vis, Vector2(signf(res.attack_direction.x), -0.2), Color("#fff5d2"), 1.0)


func _on_gas_attribute_changed(info: Dictionary) -> void:
	if String(info.get("attribute_id", "")) == "health":
		hp_changed.emit(hp, max_hp)


func _on_gas_movement_action(action: String, payload: Dictionary) -> void:
	var aid: int = int(payload.get("activation_id", 0))
	if action == "impulse_start":
		if _active_attack_instance_id > 0:
			cancel_attack("dash_cancel")
		var dur: float = maxf(0.08, float(payload.get("duration_sec", DASH_DUR)))
		var spd: float = float(payload.get("speed_px", DASH_SPEED))
		_active_dash_activation_id = aid
		_dash_t_val = dur
		var dir: float = -1.0 if facing_left else 1.0
		velocity.x = dir * spd
		velocity.y = 0.0
		dash_sound_requested.emit()
		_spawn_dust(global_position + Vector2(-dir * 4.0, -2.0), 7, -dir)
		if dash_afterimage != null:
			dash_afterimage.set_emitting(true)
			dash_afterimage.spawn_ghost()
	elif action == "impulse_stop":
		# Защита владения движением (v5.0.1 §35): очистка старого Dash A НИКОГДА не останавливает активный Dash B!
		if aid > 0 and _active_dash_activation_id > 0 and aid != _active_dash_activation_id:
			return
		_dash_t_val = 0.0
		_active_dash_activation_id = 0


func _apply_gas_tag_effect(eff_id: String, tag_name: String, dur: float) -> void:
	if ability_system == null or dur <= 0.0001:
		return
	var eff := PFGameplayEffect.new()
	eff.effect_id = eff_id
	eff.display_name = eff_id
	eff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
	eff.duration_sec = dur
	eff.asset_tags = PackedStringArray([tag_name])
	eff.granted_tags = PackedStringArray([tag_name])
	eff.stacking_policy = PFGameplayEffect.StackingPolicy.REPLACE_EXISTING
	ability_system.apply_effect_to_self(eff)


func _build_rig_fallback() -> void:
	# 1. Контактная тень под ступнями
	drop_shadow = PFDropShadow2D.new()
	drop_shadow.name = "HeroShadow"
	drop_shadow.preset_name = "contact_oval"
	drop_shadow.cast_silhouette = false
	drop_shadow.contact_radius = Vector2(9.0, 2.5)
	drop_shadow.shadow_color = Color(0.03, 0.04, 0.10, 0.62)
	add_child(drop_shadow)

	# 2. Анатомический скелет (откалиброван под пропорции Миры 47px, Pelvis CSP + Heel/Toe Pivot!)
	skeleton = PFPixelSkeleton2D.new()
	skeleton.name = "HeroSkeleton"
	skeleton.profile = PFRigProfile.builtin("bell_tuner")
	skeleton.enable_direct_smoothing = false
	skeleton.pelvis_adaptation_enabled = true
	skeleton.preview_idle_in_editor = false
	add_child(skeleton)

	# 3. Гибридный пиксельный скиннинг (1:1 SubViewport + Coherent Pixel Snap + художественные слои Миры!)
	skin = PFPixelSkin2D.new()
	skin.name = "HeroSkin"
	skin.profile_preset = "bell_tuner"
	skin.selout_lit_mix = 0.46
	skin.relight_key_amt = 0.25
	skin.relight_rim_amt = 0.34
	add_child(skin)
	skin.skeleton_path = skin.get_path_to(skeleton)
	HYBRID_ASSETS.apply_mira_hybrid_parts(skin)

	# 4. Единый микшер анимаций (Real Crossfade + Override + Additive + Annotated Sprite Frames!)
	animator = PFLayeredAnimator2D.new()
	animator.name = "HeroAnimator"
	add_child(animator)
	animator.skeleton_path = animator.get_path_to(skeleton)

	# 5. Контактная система IK ног и 7-состояний Foot Locking
	foot_stepper = PFFootStepper2D.new()
	foot_stepper.name = "HeroFootIK"
	foot_stepper.mode = PFFootStepper2D.StepperMode.HYBRID_CONTACT_LOCK
	foot_stepper.draw_standalone_legs = false
	foot_stepper.enable_foot_locking = true
	foot_stepper.enable_slope_alignment = true
	foot_stepper.step_clearance_px = 4.0
	add_child(foot_stepper)
	foot_stepper.skeleton_path = foot_stepper.get_path_to(skeleton)

	# 6. Спокойный поворот головы к ближайшей цели
	head_look = PFHeadLook2D.new()
	head_look.name = "HeroHeadLook"
	head_look.position = Vector2(0.0, -34.0)
	head_look.use_target_node = false
	head_look.turn_speed = 4.2
	head_look.skeleton_look_weight = 0.32
	head_look.max_up_deg = 22.0
	head_look.max_down_deg = 18.0
	add_child(head_look)
	head_look.skeleton_path = head_look.get_path_to(skeleton)

	# 7. Процедурный риг (критически демпфированный: мягкая посадка без «адреналиновой» вибрации!)
	proc_rig = PFProceduralRig2D.new()
	proc_rig.name = "HeroProcedural"
	proc_rig.preset_name = "samurai_poise"
	proc_rig.auto_read_parent_body = false
	proc_rig.spring_freq = 10.5
	proc_rig.spring_damping = 0.86
	proc_rig.breath_enabled = false
	proc_rig.stop_sway_strength = 0.22
	proc_rig.tilt_max_deg = 2.0
	proc_rig.land_squash = 0.16
	proc_rig.jump_stretch = 0.10
	add_child(proc_rig)
	proc_rig.skeleton_path = proc_rig.get_path_to(skeleton)

	# 8. ЕДИНЫЙ КОНТРОЛЛЕР ГИБРИДНОГО КОНВЕЙЕРА!
	anim_controller = PFAnimationController2D.new()
	anim_controller.name = "HeroAnimController"
	anim_controller.animation_mode = PFAnimationController2D.AnimationMode.HYBRID
	anim_controller.movement_style = "agile_tuner"
	anim_controller.distance_sync_locomotion = true
	anim_controller.ik_master_weight = 1.0
	anim_controller.procedural_weight = 0.26
	anim_controller.secondary_weight = 0.85
	anim_controller.walk_speed_threshold = 8.0
	anim_controller.run_speed_threshold = 56.0
	add_child(anim_controller)

	# 9. 3.1 Pixel VFX Studio — пыль шагов/рывков и вспышка контакта камертона
	dust_vfx = PFVfxEmitter2D.new()
	dust_vfx.name = "HeroDustVfx"
	dust_vfx.preset_name = "footstep_dust"
	dust_vfx.unshaded = false
	dust_vfx.world_space = true
	dust_vfx.editor_preview = false
	dust_vfx.z_index = -1
	add_child(dust_vfx)

	impact_vfx = PFVfxEmitter2D.new()
	impact_vfx.name = "HeroStrikeFlashVfx"
	impact_vfx.preset_name = "impact_flash"
	impact_vfx.unshaded = true
	impact_vfx.world_space = true
	impact_vfx.editor_preview = false
	impact_vfx.z_index = 3
	add_child(impact_vfx)

	# 10. 3.3 Advanced Trails 2D — бирюзовые afterimage рывка и золотой шлейф камертона
	dash_afterimage = PFAfterimageEmitter2D.new()
	dash_afterimage.name = "HeroDashAfterimage"
	dash_afterimage.preset_name = "jade_dash_ghost"
	dash_afterimage.emitting = false
	dash_afterimage.z_index = -1
	add_child(dash_afterimage)

	weapon_trail = PFMotionTrail2D.new()
	weapon_trail.name = "HeroWeaponTrail"
	weapon_trail.preset_name = "golden_resonance_arc"
	weapon_trail.emitting = false
	weapon_trail.width_start_px = 4.0
	weapon_trail.width_end_px = 0.5
	weapon_trail.point_lifetime = 0.22
	weapon_trail.min_sample_dist_px = 1.8
	weapon_trail.max_segment_jump_px = 76.0
	weapon_trail.crescent_taper = true
	weapon_trail.z_index = 2
	add_child(weapon_trail)

	# 11. Dynamic Decals — отпечатки шагов и трещины приземления (по подтверждённым контактам!)
	footprint_emitter = PFFootprintEmitter2D.new()
	footprint_emitter.name = "HeroFootprints"
	footprint_emitter.auto_distance_mode = false
	footprint_emitter.default_kind = PFDecalManager2D.DecalKind.FOOTPRINT_WET
	add_child(footprint_emitter)


func configure_room(terrain_cb: Callable, min_x: float, max_x: float, spawn_x: float, face_left: bool = false) -> void:
	_terrain_sampler = terrain_cb
	bounds_min_x = min_x
	bounds_max_x = max_x
	facing_left = face_left
	velocity = Vector2.ZERO
	on_floor = true
	crouching = false
	_was_on_floor = true
	_dash_t = 0.0
	var gy: float = _sample_ground(spawn_x)
	global_position = Vector2(spawn_x, gy)
	if foot_stepper != null:
		foot_stepper.set_ground_sampler(terrain_cb)
	if anim_controller != null:
		anim_controller.set_motion_state(Vector2.ZERO, true, facing_left, false, false)
		anim_controller.force_base_clip("idle", 0.0)
		anim_controller.notify_teleport()
		anim_controller.step_pipeline(0.016)
	if dust_vfx != null:
		dust_vfx.clear_particles()
	if dash_afterimage != null:
		dash_afterimage.set_emitting(false)
		dash_afterimage.clear_ghosts()
	if weapon_trail != null:
		weapon_trail.set_emitting(false)
		weapon_trail.clear_trail()


func set_look_target_provider(cb: Callable) -> void:
	_look_target_provider = cb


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


func _has_active_gas_attack() -> bool:
	if ability_system == null:
		return false
	for inst in ability_system.get_active_ability_instances():
		if inst != null and inst.is_active() and inst.definition != null:
			for at in inst.definition.ability_tags:
				if PFGameplayTagContainer.tag_matches_hierarchy(String(at), "ability.attack"):
					return true
	return false


## Боевая атака Миры — полностью мигрирована на Pixel Forge v5.1 Combat Framework + GAS (§70)!
## Поддерживает Light Combo (1->2->3), Aerial Strike, Dash Strike, Input Buffer, Swept Hitboxes и PFHitResolver.
## Старый дублирующий Legacy Showcase Combat путь полностью удалён.
func trigger_attack(force_replace: bool = false) -> int:
	if combat_component == null:
		return 0
	combat_component.set_facing_direction(Vector2.LEFT if facing_left else Vector2.RIGHT)
	if force_replace:
		if ability_system != null:
			ability_system.reset_cooldown("cooldown.attack")
		combat_component.cancel_attack(0, "force_replace_attack")
		combat_component.reset_combo("force_replace")
		var r_force: PFActivationResult = combat_component.try_start_attack("mira_light_1", null, "light_1", false, true)
		if r_force.success:
			return _active_attack_instance_id if _active_attack_instance_id > 0 else r_force.activation_id
		return 0
	combat_component.submit_action("attack.light", Vector2.LEFT if facing_left else Vector2.RIGHT)
	var active_a := combat_component.get_primary_active_attack()
	if active_a != null:
		return _active_attack_instance_id if _active_attack_instance_id > 0 else active_a.attack_instance_id
	if ability_system != null and ability_system.get_attribute_value("stamina", 100.0) < 12.0:
		stamina_depleted_feedback.emit()
	return 0


func trigger_heavy_attack() -> int:
	if combat_component == null:
		return 0
	combat_component.set_facing_direction(Vector2.LEFT if facing_left else Vector2.RIGHT)
	combat_component.submit_action("attack.heavy", Vector2.LEFT if facing_left else Vector2.RIGHT)
	var active_a := combat_component.get_primary_active_attack()
	if active_a == null and ability_system != null and ability_system.get_attribute_value("stamina", 100.0) < 18.0:
		stamina_depleted_feedback.emit()
	return active_a.attack_instance_id if active_a != null else 0


func trigger_parry() -> void:
	if combat_component != null:
		combat_component.set_facing_direction(Vector2.LEFT if facing_left else Vector2.RIGHT)
		combat_component.submit_action("defense.parry", Vector2.LEFT if facing_left else Vector2.RIGHT)


func set_blocking(active: bool) -> void:
	if combat_component == null:
		return
	if active:
		combat_component.set_facing_direction(Vector2.LEFT if facing_left else Vector2.RIGHT)
		combat_component.submit_action("defense.block", Vector2.LEFT if facing_left else Vector2.RIGHT)
	else:
		combat_component.release_action("defense.block")


## Эталонный путь GAS-способности (`resonance_strike`): безопасно отменяет текущую атаку через Combat Framework.
func trigger_resonance_strike(targeting_overrides: Dictionary = {}) -> PFActivationResult:
	if ability_system == null:
		return PFActivationResult.fail("resonance_strike", PFActivationResult.FailureReason.MISSING_ABILITY)
	if combat_component != null and not combat_component.get_active_attacks().is_empty():
		combat_component.cancel_attack(0, "replaced_by_gas_strike")
	var ctx := PFGameplayContext.make(self, ability_system, null, null, "resonance_strike")
	ctx.hit_direction = Vector2.LEFT if facing_left else Vector2.RIGHT
	if not targeting_overrides.is_empty():
		ctx.metadata["targeting_overrides"] = targeting_overrides.duplicate(true)
	return ability_system.try_activate_ability("resonance_strike", ctx)


func cancel_attack(reason: String = "cancelled") -> void:
	if combat_component != null:
		combat_component.cancel_attack(0, reason)
	if ability_system != null:
		ability_system.cancel_abilities_with_tags(PackedStringArray(["ability.attack"]), reason)
	if _active_attack_instance_id > 0 and anim_controller != null:
		var old_id: int = _active_attack_instance_id
		_active_attack_instance_id = 0
		anim_controller.interrupt_layer("upper", reason, 0.02, "suppress_pending")
		anim_controller.clear_procedural_override(old_id)
	_weapon_trail_t = 0.0
	if weapon_trail != null:
		weapon_trail.set_emitting(false)


func get_active_attack_instance_id() -> int:
	return _active_attack_instance_id


func is_attacking() -> bool:
	return _active_attack_instance_id > 0 or _has_active_gas_attack()


func can_cancel_attack() -> bool:
	if _active_attack_instance_id <= 0 or anim_controller == null:
		return true
	return anim_controller.can_interrupt_layer("upper", 0.55)


func trigger_interaction() -> void:
	if anim_controller != null:
		anim_controller.play_oneshot("interaction", "upper", 0.05, 1.0, "suppress_pending")


func trigger_dash() -> void:
	if ability_system != null:
		var ctx := PFGameplayContext.make(self, ability_system, self, ability_system, "dash")
		ctx.hit_direction = Vector2.LEFT if facing_left else Vector2.RIGHT
		ability_system.try_activate_ability("dash", ctx)
		return
	if _dash_t > 0.0:
		return
	if _active_attack_instance_id > 0:
		cancel_attack("dash_cancel")
	_dash_t = DASH_DUR
	var dir: float = -1.0 if facing_left else 1.0
	velocity.x = dir * DASH_SPEED
	velocity.y = 0.0
	dash_sound_requested.emit()
	_spawn_dust(global_position + Vector2(-dir * 4.0, -2.0), 7, -dir)
	if dash_afterimage != null:
		dash_afterimage.set_emitting(true)
		dash_afterimage.spawn_ghost()


func trigger_fire_dash() -> PFActivationResult:
	if ability_system == null:
		return PFActivationResult.fail("fire_dash", PFActivationResult.FailureReason.MISSING_ABILITY)
	var ctx := PFGameplayContext.make(self, ability_system, self, ability_system, "fire_dash")
	ctx.hit_direction = Vector2.LEFT if facing_left else Vector2.RIGHT
	return ability_system.try_activate_ability("fire_dash", ctx)


func take_damage(amount: int, from_x: float) -> void:
	if _dash_t > 0.0:
		return
	if ability_system != null and (ability_system.has_tag("state.invulnerable") or ability_system.has_tag("state.dashing")):
		return
	if _active_attack_instance_id > 0:
		cancel_attack("hurt_interrupt")
	var eff_dmg: float = float(amount)
	if not allow_hero_death:
		eff_dmg = minf(eff_dmg, maxf(0.0, float(hp - 1)))
	if ability_system != null:
		if eff_dmg > 0.0:
			var dmg_eff := PFGameplayEffect.new()
			dmg_eff.effect_id = "ge_hero_damage"
			dmg_eff.duration_policy = PFGameplayEffect.DurationPolicy.INSTANT
			dmg_eff.modifiers.append(PFAttributeModifier.make("health", PFAttributeModifier.Operation.ADD, -eff_dmg))
			ability_system.apply_effect_to_self(dmg_eff)
		ability_system.send_gameplay_event("event.damage.received", float(amount), {"from_x": from_x})
		_invuln_t = 0.85
	else:
		hp = maxi(1, hp - amount)
	var kb_dir: float = -1.0 if global_position.x < from_x else 1.0
	velocity = Vector2(kb_dir * 115.0, -110.0)
	on_floor = false
	if proc_rig != null:
		proc_rig.trigger_bump(Vector2(kb_dir, -0.4), 1.3)
	if anim_controller != null:
		anim_controller.trigger_additive("add_hurt_flinch", 1.0)
		anim_controller.play_oneshot("hurt", "upper", 0.03, 1.0, "suppress_pending")
	var mgr: PFJuiceManager = PFJuiceManager.find(get_tree())
	if mgr != null:
		mgr.play_preset("light_hit", skin, Vector2(kb_dir, 0.0))
	hp_changed.emit(hp, max_hp)


func get_weapon_tip_world(prefer_visual: bool = true) -> Vector2:
	if anim_controller != null:
		return anim_controller.get_visual_socket_world("item_tip") if prefer_visual else anim_controller.get_logical_socket_world("item_tip")
	if skeleton != null:
		return skeleton.get_joint_world("item_tip")
	return global_position + Vector2(-18.0 if facing_left else 18.0, -24.0)


func _sample_ground(wx: float) -> float:
	if _terrain_sampler.is_valid():
		var res: Variant = _terrain_sampler.call(wx)
		if res is Dictionary:
			var d: Dictionary = res as Dictionary
			return float(d.get("y", 216.0)) if bool(d.get("valid", true)) else 9999.0
		return float(res)
	return 216.0


func _on_step_confirmed(_foot_idx: int, world_pos: Vector2, heavy: bool) -> void:
	if not on_floor:
		return
	step_sound_requested.emit(heavy)
	_spawn_dust(world_pos + Vector2(0.0, -1.0), 6 if heavy else 3, -signf(velocity.x))
	if footprint_emitter != null:
		footprint_emitter.stamp_footstep(world_pos, -1.0 if facing_left else 1.0, heavy)


func _on_controller_clip_finished(layer_name: String, _clip_name: String, instance_id: int) -> void:
	if layer_name == "upper" and instance_id > 0:
		if anim_controller != null:
			anim_controller.clear_procedural_override(instance_id)
		if instance_id == _active_attack_instance_id:
			_active_attack_instance_id = 0


func _on_controller_clip_interrupted(layer_name: String, _clip_name: String, instance_id: int, _reason: String) -> void:
	if layer_name == "upper" and instance_id > 0:
		if anim_controller != null:
			anim_controller.clear_procedural_override(instance_id)
		if instance_id == _active_attack_instance_id:
			_active_attack_instance_id = 0


func _on_controller_anim_event(ev_info: Dictionary) -> void:
	var ev: String = String(ev_info.get("event", ""))
	var inst_id: int = int(ev_info.get("playback_instance_id", 0))
	if ev == "footstep" and on_floor:
		var use_frame_step: bool = (
			anim_controller == null
			or anim_controller.display_mode == PFAnimationController2D.DisplayMode.FULL_SPRITE
			or anim_controller.animation_mode == PFAnimationController2D.AnimationMode.AUTHORED
		)
		if use_frame_step:
			var foot_p: Vector2 = anim_controller.get_authoritative_foot_world(_step_alt_near, true) if anim_controller != null else global_position
			_step_alt_near = not _step_alt_near
			_on_step_confirmed(0 if _step_alt_near else 1, foot_p, false)
	elif ev == "skid_dust" and on_floor:
		var foot_p: Vector2 = anim_controller.get_authoritative_foot_world(true, true) if anim_controller != null else global_position
		_spawn_dust(foot_p + Vector2(0.0, -1.0), 5, signf(velocity.x))
	elif ev == "heavy_land" and on_floor:
		_on_step_confirmed(0, global_position, true)
	elif ev == "strike_hit":
		# Строгая фильтрация v4.2.1: игнорируем любые события отменённого или постороннего экземпляра!
		if _active_attack_instance_id <= 0 or inst_id != _active_attack_instance_id:
			return
		var dir: float = -1.0 if facing_left else 1.0
		_last_attack_event_info = ev_info.duplicate(true)
		# Осознанное разделение источников геометрии (§61: LOGICAL — игровая геометрия удара, VISUAL — вспышка/искры на нарисованном камертоне!)
		_last_attack_logical_segment = anim_controller.get_weapon_segment_world(PFAnimationController2D.GeometrySource.LOGICAL) if anim_controller != null else {}
		_last_attack_visual_segment = anim_controller.get_weapon_segment_world(PFAnimationController2D.GeometrySource.VISUAL) if anim_controller != null else {}
		var tip_visual: Vector2 = ev_info.get("event_socket_world_visual", _last_attack_visual_segment.get("tip", get_weapon_tip_world(true))) as Vector2
		var hit_p: Vector2 = global_position + Vector2(dir * 24.0, -22.0)
		if not _last_attack_logical_segment.is_empty() and _last_attack_logical_segment.has("root") and _last_attack_logical_segment.has("tip"):
			var l_root: Vector2 = _last_attack_logical_segment["root"] as Vector2
			var l_tip: Vector2 = _last_attack_logical_segment["tip"] as Vector2
			hit_p = l_root.lerp(l_tip, 0.75)
		elif ev_info.has("event_socket_world_logical"):
			hit_p = ev_info["event_socket_world_logical"] as Vector2
		strike_impact.emit(hit_p, dir, 36.0)
		_spawn_dust(tip_visual, 4, dir)
		if impact_vfx != null:
			impact_vfx.emit_burst(4, tip_visual, Vector2(dir, -0.2), Color("#fff5d2"), 0.9)


func _spawn_dust(wpos: Vector2, count: int, dir_x: float) -> void:
	if dust_vfx != null:
		var dv := Vector2(dir_x, -0.55) if absf(dir_x) > 0.05 else Vector2(0.0, -1.0)
		dust_vfx.emit_burst(count, wpos, dv)


var _airborne_tag_handle: int = 0

func _sync_airborne_tag() -> void:
	if ability_system == null:
		return
	if not on_floor and _airborne_tag_handle <= 0:
		_airborne_tag_handle = ability_system.tags.add_tag_owned("state.airborne", "hero_loco", "state", "hero_air")
	elif on_floor and _airborne_tag_handle > 0:
		ability_system.tags.remove_tag_handle(_airborne_tag_handle)
		_airborne_tag_handle = 0


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return
	_sync_airborne_tag()
	if combat_component != null:
		combat_component.set_facing_direction(Vector2.LEFT if facing_left else Vector2.RIGHT)

	_coyote_t = maxf(0.0, _coyote_t - dt)
	_jump_buf_t = maxf(0.0, _jump_buf_t - dt)

	# 1. Ввод игрока или QA-драйвера
	var move_x: float = 0.0
	var walk_mod: bool = false
	var want_crouch: bool = false
	var want_jump: bool = false
	var want_attack: bool = false
	var want_dash: bool = false
	if input_override_active:
		move_x = clampf(override_move_x, -1.0, 1.0)
		walk_mod = override_walk_only
		want_crouch = override_crouch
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
		walk_mod = Input.is_key_pressed(KEY_ALT)
		want_crouch = Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
		if Input.is_action_just_pressed("ui_accept") or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_SPACE):
			if on_floor or _coyote_t > 0.0:
				want_jump = true
		var light_down: bool = Input.is_key_pressed(KEY_J) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		var heavy_down: bool = Input.is_key_pressed(KEY_K) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		var parry_down: bool = Input.is_key_pressed(KEY_L)
		var dash_down: bool = Input.is_key_pressed(KEY_SHIFT)
		var interact_down: bool = Input.is_key_pressed(KEY_E)
		# Боевые действия и рывок срабатывают строго по переднему фронту нажатия (edge-triggered),
		# чтобы удержание клавиши не спамило буфер ввода и не обрывало анимацию комбо!
		if light_down and not _prev_light_down:
			want_attack = true
		if heavy_down and not _prev_heavy_down:
			trigger_heavy_attack()
		if parry_down and not _prev_parry_down:
			trigger_parry()
		set_blocking(Input.is_key_pressed(KEY_U))
		if dash_down and not _prev_dash_down:
			want_dash = true
		if interact_down and not _prev_interact_down:
			trigger_interaction()
		_prev_light_down = light_down
		_prev_heavy_down = heavy_down
		_prev_parry_down = parry_down
		_prev_dash_down = dash_down
		_prev_interact_down = interact_down

	crouching = want_crouch and on_floor and absf(move_x) < 0.1
	if want_jump:
		_jump_buf_t = JUMP_BUFFER
	if want_attack:
		trigger_attack()
	if want_dash:
		trigger_dash()

	# 2. Движение и физика шагов по рельефу комнат (скорость читается из GAS movement_speed!)
	var gas_run_spd: float = ability_system.get_attribute_value("movement_speed", RUN_SPEED) if ability_system != null else RUN_SPEED
	var speed_scale: float = gas_run_spd / RUN_SPEED
	var max_spd: float = (WALK_SPEED * speed_scale) if walk_mod else gas_run_spd
	if _dash_t > 0.0:
		_dash_t = maxf(0.0, _dash_t - dt)
		velocity.y = 0.0
	else:
		if absf(move_x) > 0.08:
			facing_left = move_x < 0.0
			velocity.x = move_toward(velocity.x, move_x * max_spd, RUN_ACCEL * dt)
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

	var raw_next_x: float = global_position.x + velocity.x * dt
	var next_x: float = clampf(raw_next_x, bounds_min_x, bounds_max_x)
	if absf(next_x - raw_next_x) > 0.01:
		velocity.x = 0.0
	var ground_y: float = _sample_ground(next_x)
	var next_y: float = global_position.y + velocity.y * dt

	if on_floor:
		if ground_y < 9000.0 and absf(ground_y - global_position.y) <= 17.5:
			next_y = PFGrid.damp_float(global_position.y, ground_y, 28.0, dt)
			if absf(next_y - ground_y) < 0.5:
				next_y = ground_y
			velocity.y = 0.0
			_coyote_t = COYOTE_TIME
		else:
			on_floor = false
			_coyote_t = COYOTE_TIME
	else:
		if ground_y < 9000.0 and next_y >= ground_y and velocity.y >= 0.0:
			next_y = ground_y
			on_floor = true
			if not _was_on_floor and velocity.y > 75.0:
				step_sound_requested.emit(velocity.y > 200.0)
				_spawn_dust(Vector2(next_x, ground_y), 6, 0.0)
				if proc_rig != null:
					proc_rig.trigger_land(clampf(velocity.y / 260.0, 0.45, 1.3))
			velocity.y = 0.0

	_was_on_floor = on_floor
	global_position = Vector2(next_x, next_y)

	# 3. Обновляем цель взгляда и передаём состояние в единый детерминированный PFAnimationController2D!
	if head_look != null:
		var default_look := global_position + Vector2(-56.0 if facing_left else 56.0, -34.0)
		var look_tgt: Vector2 = default_look
		if _look_target_provider.is_valid():
			var cand: Variant = _look_target_provider.call(global_position)
			if cand is Vector2:
				var cv: Vector2 = cand as Vector2
				var dx: float = cv.x - global_position.x
				var same_side: bool = (dx <= -28.0) if facing_left else (dx >= 28.0)
				if same_side and cv.distance_to(global_position) < 150.0:
					look_tgt = cv
		head_look.manual_target_world = look_tgt

	if drop_shadow != null:
		var h_above: float = maxf(0.0, ground_y - global_position.y) if ground_y < 9000.0 else 48.0
		drop_shadow.height_px = h_above
		drop_shadow.position = Vector2(0.0, h_above)

	if anim_controller != null:
		anim_controller.set_motion_state(velocity, on_floor, facing_left, crouching, _dash_t > 0.0)

	# 4. Синхронизация шлейфа камертона и afterimage рывка
	if dash_afterimage != null:
		dash_afterimage.set_emitting(_dash_t > 0.0)
	if _weapon_trail_t > 0.0:
		_weapon_trail_t = maxf(0.0, _weapon_trail_t - dt)
		if _weapon_trail_t <= 0.0 and weapon_trail != null:
			weapon_trail.set_emitting(false)
