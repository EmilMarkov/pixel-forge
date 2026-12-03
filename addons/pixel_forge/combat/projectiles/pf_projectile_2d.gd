@tool
class_name PFProjectile2D
extends Node2D
## Переиспользуемый боевой снаряд с непрерывной swept-проверкой, относительным движением целей и единым PFHitResolver (Pixel Forge v5.1.1, §§54-56).
##
## Ключевые гарантии v5.1.1:
## - Независимый снаряд (`bound_to_ability_lifetime = false`) переживает завершение запустившей способности и смерть/удаление источника;
## - Связанный снаряд (`bound_to_ability_lifetime = true`) гарантированно уничтожается при завершении, отмене или смерти источника (§55);
## - Строгий порядок «стена до цели» (§54): при наличии стены между `_prev_pos` и контактом цели попадание сквозь стену отклоняется;
## - Точное `estimated_contact_time` внутри тика и полная поддержка участия в пофазном `PFCombatCoordinator2D` (§56)!

signal projectile_hit(result: PFHitResult)
signal projectile_despawned(reason: String)

enum DespawnPolicy {
	QUEUE_FREE = 0,
	DISABLE_ONLY = 1,
}

static var _next_stable_seq: int = 1

@export var projectile_id: String = "proj_resonance_bolt"
@export var speed_px: float = 240.0
@export var gravity_px: float = 0.0
@export var lifetime_sec: float = 2.0
@export var radius_px: float = 5.0
@export var attack_priority: int = 10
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
var source_stable_id: String = ""
var projectile_stable_id: String = ""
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
var coordinated_mode: bool = false
var _prev_pos: Vector2 = Vector2.ZERO
var _hb_def: PFHitboxDefinition = null
var _sim_tick: int = 0

# Отложенное завершение шага (для пофазного координатора)
var _pending_end_pos: Vector2 = Vector2.ZERO
var _pending_hit_env: bool = false
var _pending_env_stop_t: float = 1.0
var _has_pending_step: bool = false


func set_coordinated_mode(enabled: bool) -> void:
	coordinated_mode = enabled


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

	var seq: int = _next_stable_seq
	_next_stable_seq += 1
	projectile_stable_id = "%s#%06d" % [projectile_id, seq]
	if p_src_asc != null and is_instance_valid(p_src_asc) and p_src_asc.has_method("get_stable_actor_key"):
		source_stable_id = String(p_src_asc.call("get_stable_actor_key"))
	elif p_source != null and is_instance_valid(p_source):
		source_stable_id = String(p_source.name)
	else:
		source_stable_id = projectile_stable_id

	# Захватываем характеристики источника в момент выпуска (независимый снаряд переживает смерть/free источника!)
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
	if Engine.is_editor_hint() or manual_step_mode or coordinated_mode or is_despawned:
		return
	step_projectile(delta)


## Фаза сбора кандидатов для пофазного тика (используется и локальным `step_projectile`, и `PFCombatCoordinator2D`, §3.1, §§54, 56).
func step_and_collect_requests(
	dt: float,
	hurtbox_snapshots: Array = [],
	world_tick_start: float = -1.0,
	world_tick: int = -1
) -> Array[Dictionary]:
	var ops: Array[Dictionary] = []
	_has_pending_step = false
	if is_despawned or dt <= 0.0 or is_nan(dt) or is_inf(dt):
		return ops

	# Если снаряд привязан к источнику и источник погиб/освобождён (§55)
	if bound_to_ability_lifetime:
		if source_entity == null or not is_instance_valid(source_entity):
			despawn("bound_source_freed")
			return ops
		if source_asc != null and is_instance_valid(source_asc) and source_asc.has_method("has_tag") and bool(source_asc.call("has_tag", "state.dead")):
			despawn("bound_source_died")
			return ops

	_sim_tick += 1
	var prev_elapsed: float = elapsed_time
	elapsed_time += dt
	if elapsed_time >= lifetime_sec:
		despawn("lifetime_expired")
		return ops

	_prev_pos = global_position
	if absf(gravity_px) > 0.001:
		velocity.y += gravity_px * dt
	var next_pos: Vector2 = _prev_pos + velocity * dt
	if velocity.length() > 0.001:
		rotation = velocity.angle()

	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state if is_inside_tree() else null
	if space == null:
		_pending_end_pos = next_pos
		_pending_hit_env = false
		_pending_env_stop_t = 1.0
		_has_pending_step = true
		return ops

	# 1. Проверка столкновения с окружением ДО проверки целей (§54: стена перед целью!)
	var env_stop_t: float = 1.0
	var hit_env: bool = false
	var env_hit_pos: Vector2 = next_pos
	var full_dist: float = _prev_pos.distance_to(next_pos)
	if stop_on_environment and environment_collision_mask != 0:
		var rq := PhysicsRayQueryParameters2D.create(_prev_pos, next_pos, environment_collision_mask)
		rq.collide_with_bodies = true
		rq.collide_with_areas = false
		rq.hit_from_inside = true
		if source_entity != null and is_instance_valid(source_entity) and source_entity is CollisionObject2D:
			rq.exclude = [(source_entity as CollisionObject2D).get_rid()]
		var env_hit: Dictionary = space.intersect_ray(rq)
		if not env_hit.is_empty():
			hit_env = true
			env_hit_pos = env_hit["position"] as Vector2
			env_stop_t = clampf(_prev_pos.distance_to(env_hit_pos) / maxf(0.0001, full_dist), 0.0, 1.0)

	# 2. Непрерывная swept-проверка целей на участке [_prev_pos -> env_hit_pos] с поддержкой движущихся Hurtboxes!
	var src_valid_entity: Node = source_entity if (source_entity != null and is_instance_valid(source_entity)) else null
	var src_valid_asc: Node = source_asc if (source_asc != null and is_instance_valid(source_asc)) else null
	var src_valid_combat: Node = source_combat if (source_combat != null and is_instance_valid(source_combat)) else null

	var sweep_res: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, _hb_def,
		_prev_pos, _prev_pos,
		env_hit_pos, env_hit_pos,
		0.0, 1.0,
		src_valid_entity, src_valid_asc,
		"projectile", "projectile_sweep",
		false, radius_px, projectile_id, projectile_id, attack_priority, 1.0,
		false, false, hurtbox_snapshots
	)
	var raw_cands: Array[PFHitCandidate] = sweep_res["candidates"] as Array[PFHitCandidate]

	# Фильтр «стена раньше цели» (§54): не допускаем попадание радиусом снаряда сквозь тонкую стену в цель позади!
	var filtered_cands: Array[PFHitCandidate] = []
	for c in raw_cands:
		if hit_env and stop_on_environment and environment_collision_mask != 0:
			var tgt_probe: Vector2 = c.contact_position
			if c.hurtbox != null and is_instance_valid(c.hurtbox):
				tgt_probe = c.hurtbox.global_position
			elif c.target_entity is Node2D and is_instance_valid(c.target_entity):
				tgt_probe = (c.target_entity as Node2D).global_position
			var los_q := PhysicsRayQueryParameters2D.create(_prev_pos, tgt_probe, environment_collision_mask)
			los_q.collide_with_bodies = true
			los_q.collide_with_areas = false
			los_q.hit_from_inside = true
			if src_valid_entity is CollisionObject2D:
				los_q.exclude = [(src_valid_entity as CollisionObject2D).get_rid()]
			var los_hit: Dictionary = space.intersect_ray(los_q)
			if not los_hit.is_empty():
				var wall_d: float = _prev_pos.distance_to(los_hit["position"] as Vector2)
				var tgt_d: float = _prev_pos.distance_to(tgt_probe)
				if wall_d < tgt_d - 0.25:
					continue
		# Пересчитываем contact_time_01 в масштаб полного тика [0, env_stop_t]
		c.contact_time_01 = clampf(c.contact_time_01 * env_stop_t, 0.0, 1.0)
		c.attack_priority = attack_priority
		c.source_stable_id = source_stable_id
		filtered_cands.append(c)

	var sorted_cands: Array[PFHitCandidate] = PFHitResolver.collapse_multi_hurtbox_per_target(
		PFHitResolver.sort_candidates_deterministic(filtered_cands, attack_priority), false
	)

	var move_dir: Vector2 = velocity.normalized() if velocity.length() > 0.001 else Vector2.RIGHT
	for cand in sorted_cands:
		var req := PFHitRequest.new()
		req.attack_instance_id = attack_instance_id
		req.ability_activation_id = ability_activation_id
		req.attack_priority = attack_priority
		req.source_stable_id = source_stable_id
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
		req.is_projectile = true
		req.captured_source_attributes = captured_source_attributes

		# Строгое разделение мирового времени контакта и локальных часов источника/цели (§3.1):
		# НИКОГДА не используем локальное время существования снаряда `elapsed_time` как мировое время контакта!
		var world_frac: float = clampf(cand.contact_time_01, 0.0, 1.0)
		var eff_world_start: float = world_tick_start
		var eff_world_tick: int = world_tick
		if eff_world_start < 0.0:
			if cand.target_combat is PFCombatComponent and is_instance_valid(cand.target_combat):
				var tcc_w := cand.target_combat as PFCombatComponent
				eff_world_start = tcc_w.combat_time.get_last_world_tick_start()
				eff_world_tick = tcc_w.combat_time.get_last_world_tick()
			elif src_valid_combat is PFCombatComponent:
				var scc_w := src_valid_combat as PFCombatComponent
				eff_world_start = scc_w.combat_time.get_last_world_tick_start()
				eff_world_tick = scc_w.combat_time.get_last_world_tick()
			else:
				eff_world_start = float(Time.get_ticks_usec()) * 0.000001 - dt
				eff_world_tick = _sim_tick
		req.world_simulation_tick = eff_world_tick
		req.world_contact_fraction = world_frac
		req.world_contact_time = eff_world_start + dt * world_frac
		req.has_world_contact_time = true
		req.compute_world_contact_quantized_key()

		if src_valid_combat is PFCombatComponent:
			req.source_local_gameplay_time = (src_valid_combat as PFCombatComponent).combat_time.world_fraction_to_local_time(world_frac)
		else:
			req.source_local_gameplay_time = prev_elapsed + dt * world_frac

		var base_tick_start: float = eff_world_start
		var base_tick_dur: float = dt
		if cand.target_combat is PFCombatComponent and is_instance_valid(cand.target_combat):
			var tcc := cand.target_combat as PFCombatComponent
			req.target_local_gameplay_time = tcc.combat_time.world_fraction_to_local_time(world_frac)
			req.has_target_local_gameplay_time = true
			base_tick_start = tcc.combat_time.get_last_tick_start_time()
			base_tick_dur = maxf(0.00001, tcc.combat_time.get_last_tick_duration())
		else:
			req.target_local_gameplay_time = req.world_contact_time
			req.has_target_local_gameplay_time = false

		req.tick_start_time = base_tick_start
		req.tick_duration = base_tick_dur
		req.contact_time_01 = world_frac
		req.detection_time = eff_world_start + dt
		req.estimated_contact_time = req.world_contact_time
		req.resolution_time = eff_world_start + dt
		req.event_time = req.world_contact_time
		req.contact_time_accuracy = "projectile_swept_interpolated"

		req.combat_context = PFCombatContext.make(src_valid_entity, src_valid_asc, src_valid_combat, null, attack_instance_id, ability_activation_id)
		req.combat_context.defender = cand.target_entity
		req.combat_context.target_asc = cand.target_asc
		req.combat_context.target_combat = cand.target_combat
		req.combat_context.hitbox_id = projectile_id
		req.combat_context.hurtbox_id = cand.hurtbox_id
		req.combat_context.body_region = cand.body_region
		req.combat_context.contact_position = cand.contact_position
		req.combat_context.contact_normal = cand.contact_normal
		req.combat_context.attack_direction = move_dir
		req.combat_context.sync_to_gameplay_context()

		ops.append({
			"req": req,
			"kind": "projectile",
			"projectile": self,
			"owner_cc": src_valid_combat,
		})

	_pending_end_pos = env_hit_pos if hit_env else next_pos
	_pending_hit_env = hit_env
	_pending_env_stop_t = env_stop_t
	_has_pending_step = true
	return ops


func apply_coordinated_hit_result(res: PFHitResult, cand: PFHitCandidate) -> void:
	if is_despawned or res == null:
		return
	projectile_hit.emit(res)
	var allowed_hits: int = maxi(max_hits, pierce_count + 1)
	if res.is_accepted_hit() or res.blocked or res.parried:
		hits_landed += 1
		if hits_landed >= allowed_hits or res.parried:
			if cand != null:
				global_position = cand.contact_position
			despawn("max_hits_reached" if hits_landed >= allowed_hits else "parried")


func finalize_coordinated_step() -> void:
	if not _has_pending_step:
		return
	_has_pending_step = false
	if is_despawned:
		return
	global_position = _pending_end_pos
	queue_redraw()
	if _pending_hit_env and _pending_env_stop_t <= 1.0:
		despawn("environment_collision")


func step_projectile(dt: float) -> void:
	if is_despawned or dt <= 0.0:
		return
	var ops: Array[Dictionary] = step_and_collect_requests(dt, [])
	for op in ops:
		if is_despawned:
			break
		var req: PFHitRequest = op["req"] as PFHitRequest
		var res: PFHitResult = PFHitResolver.resolve_hit(req)
		apply_coordinated_hit_result(res, req.candidate)
	finalize_coordinated_step()


func despawn(reason: String = "despawned") -> void:
	if is_despawned:
		return
	is_despawned = true
	_has_pending_step = false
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
