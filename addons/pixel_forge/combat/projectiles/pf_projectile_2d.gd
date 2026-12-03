@tool
class_name PFProjectile2D
extends Node2D
## Переиспользуемый боевой снаряд с непрерывной swept-проверкой и единым PFHitResolver (Pixel Forge v5.1, §§64-66).
##
## Ключевые гарантии (§66):
## - Независимый снаряд переживает завершение запустившей способности и даже смерть/удаление источника
##   за счёт сохранённого PFCombatContext и захваченных характеристик (`captured_source_attributes`);
## - НЕ создаёт вторую систему урона — все попадания идут строго через PFHitResolver.resolve_hit();
## - Поддерживает быстрое движение (swept segment + world raycast), пробивание (`pierce_count`),
##   столкновение с окружением (`environment_collision_mask`), гравитацию и lifetime.

signal projectile_hit(result: PFHitResult)
signal projectile_despawned(reason: String)

enum DespawnPolicy {
	QUEUE_FREE = 0,
	DISABLE_ONLY = 1,
}

@export var projectile_id: String = "proj_resonance_bolt"
@export var speed_px: float = 240.0
@export var gravity_px: float = 0.0
@export var lifetime_sec: float = 2.0
@export var radius_px: float = 5.0
@export_flags_2d_physics var target_collision_mask: int = 0xFFFFFFFF
@export_flags_2d_physics var environment_collision_mask: int = 1
@export var pierce_count: int = 0              ## 0 = остановка при первом попадании; >0 = число пробитий
@export var max_hits: int = 1
@export var stop_on_environment: bool = true
@export var bound_to_ability_lifetime: bool = false
@export var despawn_policy: DespawnPolicy = DespawnPolicy.QUEUE_FREE
@export var manual_step_mode: bool = false
@export var color: Color = Color("#7ef5ff")
@export var core_color: Color = Color("#ffffff")
@export var spawn_cue_tag: String = "cue.combat.projectile_spawn"
@export var impact_cue_tag: String = "cue.combat.hit"

var source_entity: Node = null
var source_asc: Node = null
var source_combat: Node = null
var ability_activation_id: int = 0
var attack_instance_id: int = 0
var damage_profile: PFDamageProfile = null
var team_policy: PFTargetingQuery2D.TeamPolicy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
var captured_source_attributes: Dictionary = {}
var velocity: Vector2 = Vector2.RIGHT * 240.0
var rng_seed: int = 0

var hit_registry: PFHitRegistry = PFHitRegistry.new()
var elapsed_time: float = 0.0
var hits_landed: int = 0
var is_despawned: bool = false
var _prev_pos: Vector2 = Vector2.ZERO
var _hb_def: PFHitboxDefinition = null
var _sim_tick: int = 0


func launch(
	p_source: Node,
	p_src_asc: Node,
	p_src_combat: Node,
	p_origin: Vector2,
	p_dir: Vector2,
	p_damage: PFDamageProfile,
	p_activation_id: int = 0,
	p_attack_instance_id: int = 0
) -> void:
	source_entity = p_source
	source_asc = p_src_asc
	source_combat = p_src_combat
	ability_activation_id = p_activation_id
	attack_instance_id = p_attack_instance_id
	damage_profile = p_damage
	global_position = p_origin
	_prev_pos = p_origin
	var d: Vector2 = p_dir.normalized() if p_dir.length() > 0.001 else Vector2.RIGHT
	velocity = d * speed_px
	rotation = d.angle()

	# Захватываем характеристики источника в момент выпуска, чтобы снаряд безопасно работал даже после смерти/удаления источника (§66)!
	captured_source_attributes.clear()
	if p_src_asc != null and is_instance_valid(p_src_asc) and p_src_asc.has_method("get_attribute_ids"):
		for aid in p_src_asc.call("get_attribute_ids"):
			captured_source_attributes[String(aid)] = float(p_src_asc.call("get_attribute_value", String(aid), 0.0))
		if p_src_asc.get("rng_seed") != null:
			rng_seed = int(p_src_asc.get("rng_seed"))

	hit_registry.clear()
	hit_registry.repeat_policy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK
	hit_registry.max_hits_per_target = 1
	hit_registry.max_total_hits = maxi(max_hits, pierce_count + 1)

	_hb_def = PFHitboxDefinition.new()
	_hb_def.hitbox_id = projectile_id
	_hb_def.shape_type = PFHitboxDefinition.ShapeType.CAPSULE
	_hb_def.attachment_mode = PFHitboxDefinition.AttachmentMode.PROJECTILE
	_hb_def.radius_px = radius_px
	_hb_def.collision_mask = target_collision_mask
	_hb_def.team_policy = team_policy
	_hb_def.enable_swept_detection = true


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or manual_step_mode or is_despawned:
		return
	step_projectile(delta)


func step_projectile(dt: float) -> void:
	if is_despawned or dt <= 0.0:
		return
	_sim_tick += 1
	elapsed_time += dt
	if elapsed_time >= lifetime_sec:
		despawn("lifetime_expired")
		return

	_prev_pos = global_position
	if absf(gravity_px) > 0.001:
		velocity.y += gravity_px * dt
	var next_pos: Vector2 = _prev_pos + velocity * dt
	if velocity.length() > 0.001:
		rotation = velocity.angle()

	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state if is_inside_tree() else null
	if space == null:
		global_position = next_pos
		queue_redraw()
		return

	# 1. Проверка столкновения с окружением (непрерывный луч _prev_pos -> next_pos)
	var env_stop_t: float = 1.0
	var hit_env: bool = false
	var env_hit_pos: Vector2 = next_pos
	if stop_on_environment and environment_collision_mask != 0:
		var rq := PhysicsRayQueryParameters2D.create(_prev_pos, next_pos, environment_collision_mask)
		rq.collide_with_bodies = true
		rq.collide_with_areas = false
		if source_entity != null and is_instance_valid(source_entity) and source_entity is CollisionObject2D:
			rq.exclude = [(source_entity as CollisionObject2D).get_rid()]
		var env_hit: Dictionary = space.intersect_ray(rq)
		if not env_hit.is_empty():
			hit_env = true
			env_hit_pos = env_hit["position"] as Vector2
			var full_d: float = _prev_pos.distance_to(next_pos)
			env_stop_t = clampf(_prev_pos.distance_to(env_hit_pos) / maxf(0.0001, full_d), 0.0, 1.0)

	# 2. Непрерывная swept-проверка целей на участке [_prev_pos -> env_hit_pos] через PFSweptHitbox2D!
	var src_valid_entity: Node = source_entity if (source_entity != null and is_instance_valid(source_entity)) else null
	var src_valid_asc: Node = source_asc if (source_asc != null and is_instance_valid(source_asc)) else null
	var src_valid_combat: Node = source_combat if (source_combat != null and is_instance_valid(source_combat)) else null

	var sweep_res: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, _hb_def,
		_prev_pos, _prev_pos,
		env_hit_pos, env_hit_pos,
		0.0, 1.0,
		src_valid_entity, src_valid_asc,
		"projectile", "projectile_sweep"
	)
	var raw_cands: Array[PFHitCandidate] = sweep_res["candidates"] as Array[PFHitCandidate]
	var sorted_cands: Array[PFHitCandidate] = PFHitResolver.collapse_multi_hurtbox_per_target(
		PFHitResolver.sort_candidates_deterministic(raw_cands), false
	)

	var allowed_hits: int = maxi(max_hits, pierce_count + 1)
	for cand in sorted_cands:
		if is_despawned:
			break
		var req := PFHitRequest.new()
		req.attack_instance_id = attack_instance_id
		req.ability_activation_id = ability_activation_id
		req.candidate = cand
		req.damage_profile = damage_profile
		req.hit_registry = hit_registry
		req.source_entity = src_valid_entity
		req.source_asc = src_valid_asc
		req.source_combat = src_valid_combat
		req.target_entity = cand.target_entity
		req.target_entity_id = cand.target_entity_id
		req.target_asc = cand.target_asc
		req.target_combat = cand.target_combat
		req.hurtbox = cand.hurtbox
		req.window_id = "projectile"
		req.hit_group = projectile_id
		req.rng_seed = rng_seed
		req.simulation_tick = _sim_tick
		req.event_time = elapsed_time
		req.is_projectile = true
		req.captured_source_attributes = captured_source_attributes
		req.combat_context = PFCombatContext.make(src_valid_entity, src_valid_asc, src_valid_combat, null, attack_instance_id, ability_activation_id)
		req.combat_context.defender = cand.target_entity
		req.combat_context.target_asc = cand.target_asc
		req.combat_context.target_combat = cand.target_combat
		req.combat_context.hitbox_id = projectile_id
		req.combat_context.hurtbox_id = cand.hurtbox_id
		req.combat_context.body_region = cand.body_region
		req.combat_context.contact_position = cand.contact_position
		req.combat_context.contact_normal = cand.contact_normal
		req.combat_context.attack_direction = velocity.normalized() if velocity.length() > 0.001 else Vector2.RIGHT
		req.combat_context.sync_to_gameplay_context()

		var res: PFHitResult = PFHitResolver.resolve_hit(req)
		projectile_hit.emit(res)
		if res.is_accepted_hit() or res.blocked or res.parried:
			hits_landed += 1
			if hits_landed >= allowed_hits or res.parried:
				global_position = cand.contact_position
				despawn("max_hits_reached" if hits_landed >= allowed_hits else "parried")
				return

	global_position = env_hit_pos if hit_env else next_pos
	queue_redraw()
	if hit_env and env_stop_t <= 1.0:
		despawn("environment_collision")


func despawn(reason: String = "despawned") -> void:
	if is_despawned:
		return
	is_despawned = true
	projectile_despawned.emit(reason)
	if despawn_policy == DespawnPolicy.QUEUE_FREE and is_inside_tree():
		queue_free()
	else:
		visible = false


func _draw() -> void:
	if is_despawned:
		return
	draw_circle(Vector2.ZERO, radius_px, color)
	draw_circle(Vector2.ZERO, maxf(1.5, radius_px * 0.45), core_color)
	draw_line(Vector2(-radius_px * 2.2, 0.0), Vector2(0.0, 0.0), Color(color.r, color.g, color.b, 0.55), maxf(1.5, radius_px * 0.7))
