@tool
class_name PFRangedCombatAbility
extends PFGameplayAbility
## Дальняя боевая способность на базе GAS + единого PFHitResolver (Pixel Forge v5.1, §§64-66).
## Поддерживает: PROJECTILE (с независимым владением в мире!), HITSCAN (мгновенный луч), AREA (взрыв/зона), BEAM (луч на ширине).
## Отмена способности до момента выпуска (`release_delay_sec`) НЕ создаёт снаряд!

enum RangedMode {
	PROJECTILE = 0,
	HITSCAN = 1,
	AREA = 2,
	BEAM = 3,
}

@export var ranged_mode: RangedMode = RangedMode.PROJECTILE
@export var damage_profile: PFDamageProfile = null
@export_range(0.0, 3.0, 0.01) var release_delay_sec: float = 0.14
@export_range(0.0, 3.0, 0.01) var recovery_sec: float = 0.16
@export var spawn_socket_name: String = "item_tip"
@export var spawn_local_offset: Vector2 = Vector2(14.0, -16.0)
@export var projectile_scene: PackedScene = null
@export var projectile_speed_px: float = 240.0
@export var projectile_radius_px: float = 5.0
@export var projectile_lifetime_sec: float = 2.0
@export var projectile_pierce_count: int = 0
@export var projectile_bound_to_ability: bool = false
@export var hitscan_range_px: float = 260.0
@export var area_radius_px: float = 42.0
@export var beam_width_px: float = 10.0
@export_flags_2d_physics var target_collision_mask: int = 0xFFFFFFFF
@export_flags_2d_physics var environment_collision_mask: int = 1
@export var team_policy: PFTargetingQuery2D.TeamPolicy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
@export var telegraph_cue_tag: String = "cue.combat.ranged_telegraph"
@export var fire_cue_tag: String = "cue.combat.ranged_fire"


func _on_activate(instance: RefCounted, asc_node: Node) -> void:
	var inst := instance as PFAbilityInstance
	var asc := asc_node as PFAbilitySystemComponent
	if inst == null or asc == null:
		return
	var context: PFGameplayContext = inst.context
	if telegraph_cue_tag != "":
		asc.execute_gameplay_cue(telegraph_cue_tag, context)

	var fire_cb := func(_i: RefCounted, _a: Node) -> bool:
		if not inst.is_active():
			return false
		if commit_policy == CommitPolicy.EXPLICIT_TASK or commit_policy == CommitPolicy.ON_EVENT:
			var cr: PFActivationResult = asc.commit_ability_instance_ex(inst)
			if not cr.success:
				asc.cancel_ability_instance(inst.activation_id, "ranged_commit_failed:" + cr.get_reason_name())
				return false
		_execute_ranged_release(inst, asc, context)
		return true

	var seq_tasks: Array[PFAbilityTask] = []
	if release_delay_sec > 0.0001:
		seq_tasks.append(PFAbilityTasks.wait_delay(release_delay_sec))
	seq_tasks.append(PFAbilityTasks.call_action(fire_cb))
	if recovery_sec > 0.0001:
		seq_tasks.append(PFAbilityTasks.wait_delay(recovery_sec))
	var seq := PFAbilityTasks.sequence(seq_tasks)
	seq.on_complete(func(_r: Dictionary) -> void:
		if inst.is_active():
			asc._finish_ability_instance(inst, PFAbilityInstance.State.ENDED, "ranged_completed")
	)
	inst.start_task(seq)


func _on_cancel(instance: RefCounted, _asc: Node, reason: String) -> void:
	_despawn_bound_projectile_if_needed(instance, "ability_cancelled:" + reason)


func _on_end(instance: RefCounted, _asc: Node, ended_normally: bool) -> void:
	# Связанный снаряд (`projectile_bound_to_ability == true`) обязан завершаться и при нормальном конце способности (§55)!
	# Независимый снаряд (`projectile_bound_to_ability == false`) продолжает жить в мире!
	_despawn_bound_projectile_if_needed(instance, "ability_ended" if ended_normally else "ability_terminated")


func _despawn_bound_projectile_if_needed(instance: RefCounted, reason: String) -> void:
	var inst := instance as PFAbilityInstance
	if inst == null or not projectile_bound_to_ability:
		return
	var proj: Variant = inst.get_runtime_var("spawned_projectile", null)
	if proj is PFProjectile2D and is_instance_valid(proj):
		(proj as PFProjectile2D).despawn(reason)


func _execute_ranged_release(inst: PFAbilityInstance, asc: PFAbilitySystemComponent, context: PFGameplayContext) -> void:
	var owner_n := asc.get_owner_actor() as Node2D
	if owner_n == null or not is_instance_valid(owner_n):
		return
	var combat: Node = PFHurtbox2D.resolve_combat_for_node(owner_n)
	var fsign: float = 1.0
	if combat != null and combat.has_method("get_facing_sign"):
		fsign = float(combat.call("get_facing_sign"))
	var aim_dir: Vector2 = context.hit_direction if (context != null and context.hit_direction.length() > 0.001) else Vector2(fsign, 0.0)
	var spawn_pos: Vector2 = owner_n.global_position + Vector2(spawn_local_offset.x * fsign, spawn_local_offset.y)
	if combat != null and combat.get("animation_adapter") != null:
		var ad: PFCombatAnimationAdapter = combat.get("animation_adapter") as PFCombatAnimationAdapter
		if ad != null and spawn_socket_name != "":
			var si: Dictionary = ad.get_logical_socket_world(spawn_socket_name)
			if bool(si.get("valid", false)):
				spawn_pos = si["position"] as Vector2

	if fire_cue_tag != "":
		var fire_ctx: PFGameplayContext = context.duplicate_context() if context != null else PFGameplayContext.new()
		fire_ctx.hit_position = spawn_pos
		fire_ctx.hit_direction = aim_dir
		asc.execute_gameplay_cue(fire_cue_tag, fire_ctx)

	match ranged_mode:
		RangedMode.PROJECTILE:
			var proj: PFProjectile2D = (projectile_scene.instantiate() as PFProjectile2D) if projectile_scene != null else PFProjectile2D.new()
			proj.projectile_id = ability_id + "_proj"
			proj.speed_px = projectile_speed_px
			proj.radius_px = projectile_radius_px
			proj.lifetime_sec = projectile_lifetime_sec
			proj.pierce_count = projectile_pierce_count
			proj.max_hits = projectile_pierce_count + 1
			proj.target_collision_mask = target_collision_mask
			proj.environment_collision_mask = environment_collision_mask
			proj.team_policy = team_policy
			proj.bound_to_ability_lifetime = projectile_bound_to_ability
			var world_parent: Node = owner_n.get_parent() if owner_n.get_parent() != null else owner_n
			world_parent.add_child(proj)
			proj.launch(owner_n, asc, combat, spawn_pos, aim_dir, damage_profile, inst.activation_id, inst.activation_id)
			inst.set_runtime_var("spawned_projectile", proj)
			if combat != null and combat.has_method("register_spawned_projectile"):
				combat.call("register_spawned_projectile", proj)
			# Если боевой компонент управляется PFCombatCoordinator2D — регистрируем снаряд в координаторе (§56)!
			if combat is PFCombatComponent and (combat as PFCombatComponent).simulation_mode == PFCombatComponent.CombatSimulationMode.COORDINATED and owner_n.is_inside_tree():
				for cn in owner_n.get_tree().get_nodes_in_group("pf_combat_coordinator"):
					if cn is PFCombatCoordinator2D and is_instance_valid(cn):
						(cn as PFCombatCoordinator2D).register_projectile(proj)
						break

		RangedMode.HITSCAN, RangedMode.BEAM:
			var space: PhysicsDirectSpaceState2D = owner_n.get_world_2d().direct_space_state if owner_n.is_inside_tree() else null
			if space == null:
				return
			var end_pos: Vector2 = spawn_pos + aim_dir.normalized() * hitscan_range_px
			if environment_collision_mask != 0:
				var rq := PhysicsRayQueryParameters2D.create(spawn_pos, end_pos, environment_collision_mask)
				rq.collide_with_bodies = true
				rq.collide_with_areas = false
				var eray: Dictionary = space.intersect_ray(rq)
				if not eray.is_empty():
					end_pos = eray["position"] as Vector2
			var hb := PFHitboxDefinition.new()
			hb.hitbox_id = ability_id + "_beam"
			hb.shape_type = PFHitboxDefinition.ShapeType.CAPSULE
			hb.radius_px = beam_width_px * 0.5 if ranged_mode == RangedMode.BEAM else 2.5
			hb.collision_mask = target_collision_mask
			hb.team_policy = team_policy
			var xf: Dictionary = PFHitbox2D.build_segment_transform(spawn_pos, end_pos, "hitscan_ray")
			var cap: Shape2D = hb.build_godot_shape(float(xf["seg_len"]))
			var cands: Array[PFHitCandidate] = PFHitResolver.collapse_multi_hurtbox_per_target(
				PFHitResolver.sort_candidates_deterministic(
					PFHitbox2D.query_shape_candidates(space, cap, xf["transform"] as Transform2D, hb, owner_n, asc, aim_dir, "ranged_fire", 1.0, "hitscan_ray", "exact_discrete")
				),
				false
			)
			var reg := PFHitRegistry.new()
			reg.max_total_hits = 1 if ranged_mode == RangedMode.HITSCAN else 16
			for c in cands:
				var req := _build_ranged_hit_request(inst, asc, combat, owner_n, c, reg, aim_dir)
				PFHitResolver.resolve_hit(req)
				if ranged_mode == RangedMode.HITSCAN:
					break

		RangedMode.AREA:
			var space_a: PhysicsDirectSpaceState2D = owner_n.get_world_2d().direct_space_state if owner_n.is_inside_tree() else null
			if space_a == null:
				return
			var center: Vector2 = spawn_pos
			if context != null:
				if context.has_hit_position:
					center = context.hit_position
				elif context.target_node is Node2D and is_instance_valid(context.target_node):
					center = (context.target_node as Node2D).global_position
			var hb_a := PFHitboxDefinition.new()
			hb_a.hitbox_id = ability_id + "_area"
			hb_a.shape_type = PFHitboxDefinition.ShapeType.CIRCLE
			hb_a.radius_px = area_radius_px
			hb_a.collision_mask = target_collision_mask
			hb_a.team_policy = team_policy
			var cands_a: Array[PFHitCandidate] = PFHitResolver.collapse_multi_hurtbox_per_target(
				PFHitResolver.sort_candidates_deterministic(
					PFHitbox2D.query_shape_candidates(space_a, hb_a.build_godot_shape(), Transform2D(0.0, center), hb_a, owner_n, asc, aim_dir, "ranged_area", 1.0, "area_query", "exact_discrete")
				),
				false
			)
			var reg_a := PFHitRegistry.new()
			reg_a.max_total_hits = 32
			for ca in cands_a:
				PFHitResolver.resolve_hit(_build_ranged_hit_request(inst, asc, combat, owner_n, ca, reg_a, (ca.contact_position - center).normalized()))


func _build_ranged_hit_request(
	inst: PFAbilityInstance,
	asc: PFAbilitySystemComponent,
	combat: Node,
	owner_n: Node2D,
	cand: PFHitCandidate,
	reg: PFHitRegistry,
	dir: Vector2
) -> PFHitRequest:
	var req := PFHitRequest.new()
	req.attack_instance_id = inst.activation_id
	req.ability_activation_id = inst.activation_id
	req.candidate = cand
	req.damage_profile = damage_profile
	req.hit_registry = reg
	req.source_entity = owner_n
	req.source_asc = asc
	req.source_combat = combat
	req.target_entity = cand.target_entity
	req.target_entity_id = cand.target_entity_id
	req.target_asc = cand.target_asc
	req.target_combat = cand.target_combat
	req.hurtbox = cand.hurtbox
	req.window_id = "ranged"
	req.hit_group = ability_id
	req.rng_seed = asc.rng_seed
	req.simulation_tick = asc.simulation_tick
	req.event_time = asc.game_time
	req.is_projectile = true
	req.combat_context = PFCombatContext.make(owner_n, asc, combat, null, inst.activation_id, inst.activation_id)
	req.combat_context.defender = cand.target_entity
	req.combat_context.target_asc = cand.target_asc
	req.combat_context.target_combat = cand.target_combat
	req.combat_context.contact_position = cand.contact_position
	req.combat_context.contact_normal = cand.contact_normal
	req.combat_context.attack_direction = dir if dir.length() > 0.001 else Vector2.RIGHT
	req.combat_context.sync_to_gameplay_context()
	return req
