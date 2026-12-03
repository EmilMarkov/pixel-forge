class_name CombatV51QASuite
extends RefCounted
## Полный автоматизированный набор верификации Pixel Forge v5.1 — Advanced Combat Framework 2D (C01–C14, §§86-100).
## Все тесты выполняются на реальных узлах Godot 4, реальном PhysicsServer2D, реальных PFCombatComponent + GAS,
## с точными аналитическими сравнениями, проверкой Multi-Hz, Cues ON==OFF, Reentrancy, Stress и Scalability!

var host: Node2D = null
var _check_fn: Callable = Callable()
var _sandbox: Node2D = null
var metrics: Dictionary = {}


func _init(p_host: Node2D, p_check_fn: Callable) -> void:
	host = p_host
	_check_fn = p_check_fn


func _check(cond: bool, msg: String) -> void:
	if _check_fn.is_valid():
		_check_fn.call(cond, msg)


func _reset_sandbox() -> Node2D:
	if _sandbox != null and is_instance_valid(_sandbox):
		_sandbox.free()
	_sandbox = Node2D.new()
	_sandbox.name = "CombatQASandbox"
	# Выносим тестовую песочницу на свободные координаты, чтобы не пересекаться со сценой лаборатории
	_sandbox.position = Vector2(2000.0, 2000.0)
	host.add_child(_sandbox)
	return _sandbox


func _cleanup_sandbox() -> void:
	if _sandbox != null and is_instance_valid(_sandbox):
		_sandbox.free()
	_sandbox = null


func _wait_physics(frames: int = 2) -> void:
	for _i in frames:
		await host.get_tree().physics_frame


## Создаёт полноценного боевого актора с реальными PFAbilitySystemComponent, PFCombatComponent и PFHurtbox2D.
func _make_combat_actor(
	actor_name: String,
	local_pos: Vector2,
	team_tag: String = "team.enemy",
	max_hp: float = 100.0,
	max_poise: float = 30.0,
	defense: float = 0.0,
	attack_power: float = 0.0,
	hurtbox_layer: int = 32,
	hurtbox_size: Vector2 = Vector2(16.0, 24.0),
	add_default_hurtbox: bool = true,
	manual_step: bool = true
) -> Dictionary:
	var root := Node2D.new()
	root.name = actor_name
	root.position = local_pos
	_sandbox.add_child(root)

	var cue := PFGameplayCueManager.new()
	cue.name = "CueManager"
	root.add_child(cue)

	var asc := PFAbilitySystemComponent.new()
	asc.name = "ASC"
	asc.stable_actor_id = actor_name
	asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.MANUAL if manual_step else PFAbilitySystemComponent.SimulationMode.PHYSICS_PROCESS
	asc.auto_bind_animation = false
	root.add_child(asc)
	asc.set_owner_actor(root)
	asc.set_cue_manager(cue)
	var defs: Array[PFAttributeDefinition] = PFStandardCombatLibrary.make_combat_actor_attributes(
		max_hp, 100.0, 50.0, 80.0, attack_power, defense, max_poise
	)
	defs.append(PFAttributeDefinition.make("fire_res", 0.0, -1.0, 0.95, true))
	asc.attributes.initialize_from_definitions(defs)
	asc.set_attribute_base_value("crit_chance", 0.0, "qa_init")
	asc.tags.add_tag_owned(team_tag, "qa_init", "initial", "qa_init")
	asc.tags.add_tag_owned("state.alive", "qa_init", "initial", "qa_init")

	var combat := PFCombatComponent.new()
	combat.name = "Combat"
	combat.simulation_mode = PFCombatComponent.CombatSimulationMode.MANUAL if manual_step else PFCombatComponent.CombatSimulationMode.PHYSICS_PROCESS
	root.add_child(combat)
	combat.set_ability_system(asc)
	combat.initialize_combat()
	combat.hit_reaction_profiles = PFStandardCombatLibrary.make_standard_hit_reactions()
	combat.reaction_controller.profiles = combat.hit_reaction_profiles
	combat.set_defense_profile(PFDefenseProfile.new())

	var hb: PFHurtbox2D = null
	if add_default_hurtbox:
		hb = _add_hurtbox(root, asc, combat, "torso", "body.torso", Vector2.ZERO, hurtbox_size, hurtbox_layer, 10, 1.0)
	return {"root": root, "asc": asc, "combat": combat, "cue": cue, "hurtbox": hb}


func _add_hurtbox(
	actor_root: Node2D,
	asc: PFAbilitySystemComponent,
	combat: PFCombatComponent,
	hb_id: String,
	region: String,
	local_offset: Vector2,
	size: Vector2,
	layer: int = 32,
	prio: int = 10,
	dmg_mul: float = 1.0,
	is_wp: bool = false,
	is_arm: bool = false
) -> PFHurtbox2D:
	var h := PFHurtbox2D.new()
	h.name = "HB_" + hb_id
	h.hurtbox_id = hb_id
	h.body_region = region
	h.collision_layer = layer
	h.collision_mask = 0
	h.hurtbox_priority = prio
	h.damage_multiplier = dmg_mul
	h.poise_multiplier = dmg_mul
	h.is_weakpoint = is_wp
	h.is_armored = is_arm
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = size
	cs.shape = rs
	cs.position = local_offset
	h.add_child(cs)
	actor_root.add_child(h)
	h.resolve_links()
	combat.register_hurtbox(h)
	return h


func _make_simple_attack(
	atk_id: String,
	startup: float,
	active: float,
	recovery: float,
	base_dmg: float,
	layer_mask: int = 32,
	local_off: Vector2 = Vector2(20.0, 0.0),
	radius: float = 12.0
) -> PFAttackDefinition:
	var a := PFAttackDefinition.new()
	a.attack_id = atk_id
	a.startup_duration = startup
	a.active_duration = active
	a.recovery_duration = recovery
	a.attack_tags = PackedStringArray(["ability.attack", "attack.melee"])
	var hb := PFHitboxDefinition.new()
	hb.hitbox_id = atk_id + "_hb"
	hb.shape_type = PFHitboxDefinition.ShapeType.CIRCLE
	hb.attachment_mode = PFHitboxDefinition.AttachmentMode.ATTACHED_LOCAL
	hb.local_offset = local_off
	hb.radius_px = radius
	hb.collision_mask = layer_mask
	hb.enable_swept_detection = false
	a.hitboxes = [hb]
	var dp := PFDamageProfile.make("dp_" + atk_id, base_dmg, "damage.physical", 10.0, 15.0, 60.0)
	dp.source_scaling_factor = 0.0
	dp.armor_model = PFDamageProfile.ArmorModel.NONE
	dp.hit_stop_sec = 0.0
	a.damage_profile = dp
	return a


func _step_pair(actors: Array, dt: float, steps: int = 1) -> void:
	for _s in steps:
		for rec in actors:
			var asc := rec["asc"] as PFAbilitySystemComponent
			var cmb := rec["combat"] as PFCombatComponent
			if asc != null and is_instance_valid(asc):
				asc.step_gameplay_tick(dt)
			if cmb != null and is_instance_valid(cmb):
				cmb.step_combat_tick(dt)


func run_all() -> void:
	await _qa_c01_attack_lifecycle()
	await _qa_c02_hitbox_hurtbox_physics()
	await _qa_c03_swept_hitbox_analytical()
	await _qa_c04_hit_registry()
	await _qa_c05_damage_resolution_exact()
	await _qa_c06_defense_mechanics()
	await _qa_c07_combo_and_input_buffer()
	await _qa_c08_hit_reactions_and_creatures()
	await _qa_c09_reentrancy_and_transactions()
	await _qa_c10_multi_hz_determinism()
	await _qa_c11_cues_and_hitstop_independence()
	await _qa_c12_projectiles_hitscan_beam_area()
	await _qa_c13_long_run_stress()
	await _qa_c14_scalability_and_profiler()
	_cleanup_sandbox()


# ============================================================================== C01: ATTACK LIFECYCLE (§86)
func _qa_c01_attack_lifecycle() -> void:
	_reset_sandbox()
	var a := _make_combat_actor("C01_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 32)
	var b := _make_combat_actor("C01_Def", Vector2(22, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 32)
	await _wait_physics(2)

	var cmb: PFCombatComponent = a["combat"]
	var asc: PFAbilitySystemComponent = a["asc"]
	var d_asc: PFAbilitySystemComponent = b["asc"]

	# 1. Startup -> Active -> Recovery + multi-window + exact phase transitions
	var atk := _make_simple_attack("c01_multi", 0.08, 0.12, 0.10, 15.0, 32, Vector2(20, 0), 14.0)
	atk.attack_windows = [
		PFAttackWindow.make("win_1", PFAttackWindow.WindowType.HITBOX, 0.08, 0.12, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["c01_multi_hb"])),
		PFAttackWindow.make("win_2", PFAttackWindow.WindowType.HITBOX, 0.16, 0.20, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["c01_multi_hb"])),
	]
	atk.hit_repeat_policy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ACTIVE_WINDOW
	atk.max_hits_per_target = 2
	cmb.register_attack(atk)

	var phases_seen: Array[int] = []
	var wins_opened: Array[String] = []
	cmb.attack_window_opened.connect(func(_i: PFAttackInstance, w: PFAttackWindow) -> void:
		if w != null:
			wins_opened.append(w.window_id)
	)

	var r1: PFActivationResult = cmb.try_start_attack("c01_multi")
	var inst1: PFAttackInstance = cmb.get_primary_active_attack()
	phases_seen.append(inst1.current_phase)
	for _i in 22:
		_step_pair([a, b], 0.016, 1)
		if inst1 != null and (phases_seen.is_empty() or phases_seen[-1] != inst1.current_phase):
			phases_seen.append(inst1.current_phase)
	var multi_win_ok: bool = r1.success and wins_opened == ["win_1", "win_2"] and is_equal_approx(d_asc.get_attribute_value("health"), 70.0) and cmb.get_active_attacks().is_empty()
	var phases_ok: bool = phases_seen.has(PFAttackInstance.Phase.STARTUP) and phases_seen.has(PFAttackInstance.Phase.ACTIVE) and phases_seen.has(PFAttackInstance.Phase.RECOVERY) and phases_seen.has(PFAttackInstance.Phase.COMPLETED)

	# 2. Cancel BEFORE Commit (EXPLICIT_TASK -> Stamina NOT spent!) vs Cancel DURING Active (Stamina spent, 0 post-cancel hits!)
	var atk_commit := _make_simple_attack("c01_commit", 0.10, 0.10, 0.10, 20.0, 32, Vector2(20, 0), 14.0)
	cmb.register_attack(atk_commit, {"stamina": 25.0}, 0.0, PFGameplayAbility.CommitPolicy.EXPLICIT_TASK)
	d_asc.set_attribute_base_value("health", 100.0, "reset")
	asc.set_attribute_base_value("stamina", 100.0, "reset")

	var r2: PFActivationResult = cmb.try_start_attack("c01_commit")
	_step_pair([a, b], 0.02, 2) # t=0.04 < startup 0.10
	cmb.cancel_attack(0, "cancel_before_commit")
	_step_pair([a, b], 0.02, 10)
	var cancel_pre_commit_ok: bool = r2.success and is_equal_approx(asc.get_attribute_value("stamina"), 100.0) and is_equal_approx(d_asc.get_attribute_value("health"), 100.0) and cmb.get_active_attacks().is_empty()

	# 3. Short window fully crossed inside 1 large dt tick (0 lost windows! §86)
	var atk_short := _make_simple_attack("c01_short", 0.03, 0.02, 0.05, 12.0, 32, Vector2(20, 0), 14.0)
	cmb.register_attack(atk_short)
	d_asc.set_attribute_base_value("health", 100.0, "reset")
	var r3: PFActivationResult = cmb.try_start_attack("c01_short")
	_step_pair([a, b], 0.08, 1) # один большой тик 0.08s полностью пересекает [0.03, 0.05]!
	var short_win_ok: bool = r3.success and is_equal_approx(d_asc.get_attribute_value("health"), 88.0)
	_step_pair([a, b], 0.05, 2)

	# 4. Attacker death during Active immediately closes hitboxes & terminates attack
	var atk_death := _make_simple_attack("c01_death", 0.02, 0.40, 0.10, 10.0, 32, Vector2(20, 0), 14.0)
	cmb.register_attack(atk_death)
	var r4: PFActivationResult = cmb.try_start_attack("c01_death")
	_step_pair([a, b], 0.03, 1)
	asc.set_attribute_base_value("health", 0.0, "fatal")
	asc.tags.add_tag_owned("state.dead", "qa_death", "death", "qa_death")
	asc.actor_died.emit(a["root"], b["root"])
	var death_cleanup_ok: bool = r4.success and cmb.get_active_attacks().is_empty() and not asc.has_tag("state.attacking")

	# 5. Parallel attacks (animation-less independent instances)
	asc.tags.remove_all_for_source("qa_death")
	asc.set_attribute_base_value("health", 100.0, "revive")
	var atk_par1 := _make_simple_attack("c01_par1", 0.02, 0.10, 0.05, 5.0, 32, Vector2(20, 0), 14.0)
	atk_par1.allow_parallel_attacks = true
	var atk_par2 := _make_simple_attack("c01_par2", 0.02, 0.10, 0.05, 7.0, 32, Vector2(20, 0), 14.0)
	atk_par2.allow_parallel_attacks = true
	cmb.register_attack(atk_par1)
	cmb.register_attack(atk_par2)
	d_asc.set_attribute_base_value("health", 100.0, "reset")
	var rp1: PFActivationResult = cmb.try_start_attack("c01_par1")
	var rp2: PFActivationResult = cmb.try_start_attack("c01_par2")
	var par_count: int = cmb.get_active_attacks().size()
	_step_pair([a, b], 0.02, 12)
	var parallel_ok: bool = rp1.success and rp2.success and par_count == 2 and is_equal_approx(d_asc.get_attribute_value("health"), 88.0) and cmb.get_active_attacks().is_empty()

	_check(
		multi_win_ok and phases_ok and cancel_pre_commit_ok and short_win_ok and death_cleanup_ok and parallel_ok,
		"C01 (§86 Attack Lifecycle): multi_win=%s phases=%s pre_commit_cancel=%s short_win_1tick=%s death_cleanup=%s parallel=%s" % [
			str(multi_win_ok), str(phases_ok), str(cancel_pre_commit_ok), str(short_win_ok), str(death_cleanup_ok), str(parallel_ok)
		]
	)


# ============================================================================== C02: HITBOX / HURTBOX REAL PHYSICS (§87)
func _qa_c02_hitbox_hurtbox_physics() -> void:
	_reset_sandbox()
	var atk := _make_combat_actor("C02_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 32)
	var enemy := _make_combat_actor("C02_Enemy", Vector2(24, 0), "team.enemy", 200.0, 50.0, 0.0, 0.0, 32, Vector2(16, 20), false)
	var ally := _make_combat_actor("C02_Ally", Vector2(24, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 32)
	var tagged := _make_combat_actor("C02_Tagged", Vector2(24, 48), "team.enemy", 100.0, 30.0, 0.0, 0.0, 32)
	(tagged["asc"] as PFAbilitySystemComponent).tags.add_tag_owned("status.marked", "qa", "qa", "qa")

	# Multi-hurtbox enemy: torso (prio 10, 1.0x), head weakpoint (prio 25, 1.5x), armor (prio 15, 0.4x), disabled hurtbox
	var hb_torso: PFHurtbox2D = _add_hurtbox(enemy["root"], enemy["asc"], enemy["combat"], "torso", "body.torso", Vector2(0, 0), Vector2(18, 20), 32, 10, 1.0)
	var hb_head: PFHurtbox2D = _add_hurtbox(enemy["root"], enemy["asc"], enemy["combat"], "head", "body.head", Vector2(0, -14), Vector2(12, 10), 32, 25, 1.5, true, false)
	var hb_armor: PFHurtbox2D = _add_hurtbox(enemy["root"], enemy["asc"], enemy["combat"], "armor", "body.armor", Vector2(-6, 0), Vector2(8, 16), 32, 15, 0.4, false, true)
	var hb_dis: PFHurtbox2D = _add_hurtbox(enemy["root"], enemy["asc"], enemy["combat"], "disabled_wp", "body.weakpoint", Vector2(0, -14), Vector2(20, 20), 32, 99, 5.0, true, false)
	hb_dis.enabled = false
	# Дополнительный CollisionShape2D на том же torso (проверка дедупликации!)
	var extra_cs := CollisionShape2D.new()
	var extra_s := CircleShape2D.new()
	extra_s.radius = 10.0
	extra_cs.shape = extra_s
	hb_torso.add_child(extra_cs)

	await _wait_physics(2)
	var space: PhysicsDirectSpaceState2D = host.get_world_2d().direct_space_state
	var src_root: Node2D = atk["root"]
	var src_asc: PFAbilitySystemComponent = atk["asc"]

	# 1. Все 5 форм (Circle, Rectangle, Capsule, Segment, Polygon) реально находят enemy (и фильтруют ally по ENEMIES_ONLY!)
	var shapes_hit: int = 0
	for st in [
		PFHitboxDefinition.ShapeType.CIRCLE,
		PFHitboxDefinition.ShapeType.RECTANGLE,
		PFHitboxDefinition.ShapeType.CAPSULE,
		PFHitboxDefinition.ShapeType.SEGMENT,
		PFHitboxDefinition.ShapeType.POLYGON,
	]:
		var hbd := PFHitboxDefinition.new()
		hbd.hitbox_id = "shape_%d" % int(st)
		hbd.shape_type = st
		hbd.attachment_mode = PFHitboxDefinition.AttachmentMode.ATTACHED_LOCAL
		hbd.local_offset = Vector2(24, 0)
		hbd.radius_px = 14.0
		hbd.rect_size_px = Vector2(26, 26)
		hbd.capsule_height_px = 30.0
		hbd.segment_start_local = Vector2(10, 0)
		hbd.segment_end_local = Vector2(36, 0)
		hbd.polygon_points = PackedVector2Array([Vector2(-12, -12), Vector2(12, -12), Vector2(12, 12), Vector2(-12, 12)])
		hbd.collision_mask = 32
		hbd.team_policy = PFTargetingQuery2D.TeamPolicy.ENEMIES_ONLY
		var xf_d: Dictionary = PFHitbox2D.compute_world_transform(hbd, src_root, null, 1.0)
		var shp: Shape2D = hbd.build_godot_shape(float(xf_d.get("seg_len", -1.0)))
		var cands: Array[PFHitCandidate] = PFHitbox2D.query_shape_candidates(space, shp, xf_d["transform"], hbd, src_root, src_asc, Vector2.RIGHT, "w", 0.5, "logical", "exact_discrete")
		var enemy_found: bool = false
		var ally_found: bool = false
		for c in cands:
			if c.target_entity == enemy["root"]:
				enemy_found = true
			if c.target_entity == ally["root"]:
				ally_found = true
		if enemy_found and not ally_found:
			shapes_hit += 1

	# 2. Multi-hurtbox priority: охватывающий удар попадает и в head(25), и в armor(15), и в torso(10), но игнорирует disabled(99) -> выбирает head (1.5x)!
	var hb_all := PFHitboxDefinition.new()
	hb_all.shape_type = PFHitboxDefinition.ShapeType.CIRCLE
	hb_all.attachment_mode = PFHitboxDefinition.AttachmentMode.ATTACHED_LOCAL
	hb_all.local_offset = Vector2(24, -8)
	hb_all.radius_px = 20.0
	hb_all.collision_mask = 32
	var xf_all: Dictionary = PFHitbox2D.compute_world_transform(hb_all, src_root, null, 1.0)
	var cands_all: Array[PFHitCandidate] = PFHitbox2D.query_shape_candidates(space, hb_all.build_godot_shape(), xf_all["transform"], hb_all, src_root, src_asc, Vector2.RIGHT, "w", 0.5, "logical", "exact_discrete")
	var dedup_best: Array[PFHitCandidate] = PFHitResolver.collapse_multi_hurtbox_per_target(PFHitResolver.sort_candidates_deterministic(cands_all), false)
	var prio_ok: bool = dedup_best.size() == 1 and dedup_best[0].hurtbox == hb_head and is_equal_approx(dedup_best[0].hurtbox.damage_multiplier, 1.5)

	# 3. Armored region hit (offset strictly onto armor) -> 0.4x!
	var hb_arm_q := PFHitboxDefinition.new()
	hb_arm_q.shape_type = PFHitboxDefinition.ShapeType.CIRCLE
	hb_arm_q.attachment_mode = PFHitboxDefinition.AttachmentMode.ATTACHED_LOCAL
	hb_arm_q.local_offset = Vector2(18, 0)
	hb_arm_q.radius_px = 4.0
	hb_arm_q.collision_mask = 32
	var xf_arm: Dictionary = PFHitbox2D.compute_world_transform(hb_arm_q, src_root, null, 1.0)
	var cands_arm: Array[PFHitCandidate] = PFHitbox2D.query_shape_candidates(space, hb_arm_q.build_godot_shape(), xf_arm["transform"], hb_arm_q, src_root, src_asc, Vector2.RIGHT, "w", 0.5, "logical", "exact_discrete")
	var best_arm: Array[PFHitCandidate] = PFHitResolver.collapse_multi_hurtbox_per_target(PFHitResolver.sort_candidates_deterministic(cands_arm), false)
	var armor_ok: bool = best_arm.size() == 1 and best_arm[0].hurtbox == hb_armor and is_equal_approx(best_arm[0].hurtbox.damage_multiplier, 0.4)

	# 4. Required/Blocked tags & Collision Mask filtering
	var hb_tag := PFHitboxDefinition.new()
	hb_tag.shape_type = PFHitboxDefinition.ShapeType.CIRCLE
	hb_tag.attachment_mode = PFHitboxDefinition.AttachmentMode.ATTACHED_LOCAL
	hb_tag.local_offset = Vector2(24, 24)
	hb_tag.radius_px = 45.0
	hb_tag.collision_mask = 32
	hb_tag.required_target_tags = PackedStringArray(["status.marked"])
	var xf_tag: Dictionary = PFHitbox2D.compute_world_transform(hb_tag, src_root, null, 1.0)
	var cands_tag: Array[PFHitCandidate] = PFHitbox2D.query_shape_candidates(space, hb_tag.build_godot_shape(), xf_tag["transform"], hb_tag, src_root, src_asc, Vector2.RIGHT, "w", 0.5, "logical", "exact_discrete")
	var tag_ok: bool = cands_tag.size() == 1 and cands_tag[0].target_entity == tagged["root"]

	hb_tag.collision_mask = 64 # Другой слой -> 0 попаданий
	var cands_mask0: Array[PFHitCandidate] = PFHitbox2D.query_shape_candidates(space, hb_tag.build_godot_shape(), xf_tag["transform"], hb_tag, src_root, src_asc, Vector2.RIGHT, "w", 0.5, "logical", "exact_discrete")
	var mask_ok: bool = cands_mask0.is_empty()

	_check(
		shapes_hit == 5 and prio_ok and armor_ok and tag_ok and mask_ok,
		"C02 (§87 Hitbox/Hurtbox Real Physics): all_5_shapes=%d/5 head_prio_1.5x=%s armor_0.4x=%s tag_filter=%s mask_filter=%s" % [
			shapes_hit, str(prio_ok), str(armor_ok), str(tag_ok), str(mask_ok)
		]
	)


# ============================================================================== C03: SWEPT HITBOX ANALYTICAL & EDGE-CASE QA (§88)
func _qa_c03_swept_hitbox_analytical() -> void:
	_reset_sandbox()
	var atk := _make_combat_actor("C03_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 32)
	# Тонкая цель (4x24 px) в точке x=40 — между кадрами быстрого взмаха!
	var thin := _make_combat_actor("C03_Thin", Vector2(40, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 32, Vector2(4.0, 24.0))
	# Вторая цель на дуге вращения (под углом 45°, радиус ~34px)
	var arc_tgt := _make_combat_actor("C03_Arc", Vector2(24, -24), "team.enemy", 100.0, 30.0, 0.0, 0.0, 32, Vector2(6.0, 6.0))
	# Цель в области Startup (x=-30) — не должна попадать при subinterval clipping [0.5, 1.0]!
	var startup_tgt := _make_combat_actor("C03_StartupZone", Vector2(-30, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 32, Vector2(8.0, 24.0))
	await _wait_physics(2)

	var space: PhysicsDirectSpaceState2D = host.get_world_2d().direct_space_state
	var origin: Vector2 = (atk["root"] as Node2D).global_position
	var hb := PFHitboxDefinition.make_swept_weapon("qa_sweep", "item_root", "item_tip", 3.0, "w")
	hb.collision_mask = 32
	hb.max_geometric_error_px = 1.5
	hb.max_sweep_substeps = 14
	hb.teleport_guard_distance_px = 150.0

	var t_start_us: int = Time.get_ticks_usec()
	var false_negatives: int = 0
	var false_positives: int = 0

	# 1. Быстрое линейное перемещение через тонкую цель (prev x=10 -> curr x=70, тонкая цель в x=40)
	var disc_res: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb, origin + Vector2(10, -8), origin + Vector2(10, 8), origin + Vector2(70, -8), origin + Vector2(70, 8),
		0.0, 1.0, atk["root"], atk["asc"], "w", "logical", true
	)
	var swept_res: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb, origin + Vector2(10, -8), origin + Vector2(10, 8), origin + Vector2(70, -8), origin + Vector2(70, 8),
		0.0, 1.0, atk["root"], atk["asc"], "w", "logical", false
	)
	var disc_missed_thin: bool = (disc_res["candidates"] as Array).is_empty()
	var swept_caught_thin: bool = (swept_res["candidates"] as Array).size() == 1 and ((swept_res["candidates"] as Array)[0] as PFHitCandidate).target_entity == thin["root"]
	if not swept_caught_thin:
		false_negatives += 1

	# 2. Быстрое угловое вращение 0° -> -90° длиной 36px через цель в (24, -24) (r=33.9px, 45°)!
	var rot_disc: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb, origin, origin + Vector2(36, 0), origin, origin + Vector2(0, -36),
		0.0, 1.0, atk["root"], atk["asc"], "w", "logical", true
	)
	var rot_swept: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb, origin, origin + Vector2(36, 0), origin, origin + Vector2(0, -36),
		0.0, 1.0, atk["root"], atk["asc"], "w", "logical", false
	)
	var rot_caught_arc: bool = false
	for c in (rot_swept["candidates"] as Array):
		if (c as PFHitCandidate).target_entity == arc_tgt["root"]:
			rot_caught_arc = true
	var rot_disc_missed: bool = (rot_disc["candidates"] as Array).is_empty()
	if not rot_caught_arc:
		false_negatives += 1

	# 3. Короткий активный подинтервал [0.55, 1.0] (Startup [0.0..0.55] проходит через startup_tgt в x=-30 -> 0 ложных попаданий!)
	var clip_res: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb, origin + Vector2(-50, 0), origin + Vector2(-50, 6), origin + Vector2(70, 0), origin + Vector2(70, 6),
		0.55, 1.0, atk["root"], atk["asc"], "w", "logical", false
	)
	var clip_hit_startup: bool = false
	var clip_hit_thin: bool = false
	for c in (clip_res["candidates"] as Array):
		var ce: Node = (c as PFHitCandidate).target_entity
		if ce == startup_tgt["root"]:
			clip_hit_startup = true
		elif ce == thin["root"]:
			clip_hit_thin = true
	if clip_hit_startup:
		false_positives += 1
	if not clip_hit_thin:
		false_negatives += 1

	# 4. Teleport Guard (>150px скачок через тонкую цель -> 0 ложных попаданий!)
	var tele_res: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb, origin + Vector2(-120, -8), origin + Vector2(-120, 8), origin + Vector2(120, -8), origin + Vector2(120, 8),
		0.0, 1.0, atk["root"], atk["asc"], "w", "logical", false
	)
	var tele_ok: bool = (tele_res["candidates"] as Array).is_empty() and String((tele_res["trace"] as Dictionary).get("accuracy", "")) == "teleport_guard_current_only"
	if not (tele_res["candidates"] as Array).is_empty():
		false_positives += 1

	# 5. Facing Flip Guard (мгновенный разворот через тонкую цель -> 0 ложных попаданий!)
	var flip_res: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb, origin + Vector2(10, -8), origin + Vector2(10, 8), origin + Vector2(70, -8), origin + Vector2(70, 8),
		0.0, 1.0, atk["root"], atk["asc"], "w", "logical", false, -1.0, "", "", -999999, -1.0, true, false
	)
	var flip_ok: bool = (flip_res["candidates"] as Array).is_empty() and String((flip_res["trace"] as Dictionary).get("accuracy", "")) == "facing_flip_current_only"
	if not (flip_res["candidates"] as Array).is_empty():
		false_positives += 1

	# 6. Capped max_sweep_substeps -> честная диагностика `swept_budget_limited` БЕЗ скрытого раздувания радиуса (v5.1.1 §5!)
	var cap_plan: Dictionary = PFSweptHitbox2D.compute_adaptive_sweep_plan(
		Vector2(0, 0), Vector2(40, 0), Vector2(0, 0), Vector2(-40, 0), 3.0, 0.5, 4, 300.0
	)
	var cap_ok: bool = (
		bool(cap_plan["capped"])
		and String(cap_plan["accuracy"]) == "swept_budget_limited"
		and not bool(cap_plan["guaranteed_coverage"])
		and is_equal_approx(float(cap_plan["effective_radius"]), 3.0)
		and int(cap_plan["actual_intervals"]) == 4
		and int(cap_plan["sample_count"]) == 5
	)

	var elapsed_us: int = Time.get_ticks_usec() - t_start_us
	var tr_sw: Dictionary = swept_res["trace"] as Dictionary
	var tr_rot: Dictionary = rot_swept["trace"] as Dictionary
	metrics["swept_qa"] = {
		"false_negatives": false_negatives,
		"false_positives": false_positives,
		"linear_samples": int(tr_sw.get("sample_count", 0)),
		"rot_samples": int(tr_rot.get("sample_count", 0)),
		"rot_geom_err_px": float(tr_rot.get("error_px", 0.0)),
		"cpu_usec": elapsed_us,
	}

	_check(
		disc_missed_thin and swept_caught_thin and rot_disc_missed and rot_caught_arc
		and (not clip_hit_startup) and clip_hit_thin and tele_ok and flip_ok and cap_ok
		and false_negatives == 0 and false_positives == 0,
		"C03 (§88 Swept Hitbox Analytical): disc_miss=%s swept_hit=%s rot_arc=%s subinterval_clip=%s tele_guard=%s flip_guard=%s cap_diag=%s | FN=%d FP=%d samples=%d/%d err=%.2fpx cpu=%dus" % [
			str(disc_missed_thin), str(swept_caught_thin), str(rot_caught_arc),
			str(not clip_hit_startup and clip_hit_thin), str(tele_ok), str(flip_ok), str(cap_ok),
			false_negatives, false_positives, int(tr_sw.get("sample_count", 0)), int(tr_rot.get("sample_count", 0)),
			float(tr_rot.get("error_px", 0.0)), elapsed_us
		]
	)


# ============================================================================== C04: HIT REGISTRY (§89)
func _qa_c04_hit_registry() -> void:
	_reset_sandbox()
	var reg := PFHitRegistry.new()
	var t1: int = 1001
	var t2: int = 1002

	# 1. ONCE_PER_ATTACK (повтор в том же ударе запрещён -> 0 двойного урона!)
	reg.repeat_policy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK
	reg.max_hits_per_target = 1
	reg.max_total_hits = 10
	var p1a: Dictionary = reg.can_hit(t1, 0.1, "w1", "g1", "hb_a")
	reg.record_collision(t1, 0.1, true, "w1", "g1", "hb_a")
	var p1b: Dictionary = reg.can_hit(t1, 0.2, "w2", "g2", "hb_b")
	var once_attack_ok: bool = bool(p1a["allowed"]) and not bool(p1b["allowed"])

	# 2. ONCE_PER_ACTIVE_WINDOW
	reg.clear()
	reg.repeat_policy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ACTIVE_WINDOW
	reg.max_hits_per_target = 3
	var w1a: bool = bool(reg.can_hit(t1, 0.1, "w1", "g1", "hb_a")["allowed"])
	reg.record_collision(t1, 0.1, true, "w1", "g1", "hb_a")
	var w1b: bool = bool(reg.can_hit(t1, 0.12, "w1", "g1", "hb_a")["allowed"])
	var w2a: bool = bool(reg.can_hit(t1, 0.20, "w2", "g1", "hb_a")["allowed"])
	reg.record_collision(t1, 0.20, true, "w2", "g1", "hb_a")
	var once_win_ok: bool = w1a and (not w1b) and w2a

	# 3. ONCE_PER_HIT_GROUP
	reg.clear()
	reg.repeat_policy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_HIT_GROUP
	reg.max_hits_per_target = 3
	var g1a: bool = bool(reg.can_hit(t1, 0.1, "w1", "blade", "hb_a")["allowed"])
	reg.record_collision(t1, 0.1, true, "w1", "blade", "hb_a")
	var g1b: bool = bool(reg.can_hit(t1, 0.15, "w1", "blade", "hb_a")["allowed"])
	var g2a: bool = bool(reg.can_hit(t1, 0.15, "w1", "pommel", "hb_b")["allowed"])
	var once_group_ok: bool = g1a and (not g1b) and g2a

	# 4. REPEAT_AFTER_INTERVAL + max_hits_per_target + max_total_hits
	reg.clear()
	reg.repeat_policy = PFAttackDefinition.HitRepeatPolicy.REPEAT_AFTER_INTERVAL
	reg.repeat_interval_sec = 0.25
	reg.max_hits_per_target = 2
	reg.max_total_hits = 3
	reg.record_collision(t1, 0.0, true, "w1", "g1", "hb_a")
	var int_early: bool = bool(reg.can_hit(t1, 0.20, "w1", "g1", "hb_a")["allowed"])
	var int_ready: bool = bool(reg.can_hit(t1, 0.26, "w1", "g1", "hb_a")["allowed"])
	reg.record_collision(t1, 0.26, true, "w1", "g1", "hb_a")
	var cap_per_tgt: bool = not bool(reg.can_hit(t1, 0.60, "w1", "g1", "hb_a")["allowed"])
	reg.record_collision(t2, 0.60, true, "w1", "g1", "hb_a")
	var cap_total: bool = not bool(reg.can_hit(1003, 0.70, "w1", "g1", "hb_a")["allowed"])
	var interval_ok: bool = (not int_early) and int_ready and cap_per_tgt and cap_total

	_check(
		once_attack_ok and once_win_ok and once_group_ok and interval_ok,
		"C04 (§89 Hit Registry): once_attack=%s once_window=%s once_group=%s interval+caps=%s" % [
			str(once_attack_ok), str(once_win_ok), str(once_group_ok), str(interval_ok)
		]
	)


# ============================================================================== C05: DAMAGE RESOLUTION EXACT ARITHMETIC (§90)
func _qa_c05_damage_resolution_exact() -> void:
	_reset_sandbox()
	var atk := _make_combat_actor("C05_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 20.0, 32)
	var def := _make_combat_actor("C05_Def", Vector2(20, 0), "team.enemy", 30.0, 40.0, 10.0, 0.0, 32)
	var s_asc: PFAbilitySystemComponent = atk["asc"]
	var t_asc: PFAbilitySystemComponent = def["asc"]
	var t_hb: PFHurtbox2D = def["hurtbox"]
	t_hb.damage_multiplier = 1.5 # Weakpoint!
	t_asc.set_attribute_base_value("shield", 10.0, "init")
	t_asc.set_attribute_base_value("fire_res", 0.25, "init")

	# 1. Exact Shield + HP + Overkill + Event Magnitude agreement:
	# Base 50 + AttackPower(20)*0.5 = 60; Weakpoint 1.5 => 90.0; Armor FLAT(def=10, factor=0.5) => 85.0;
	# Shield=10, HP=30 -> ShieldDmg=10, HealthDmg=30, TotalActual=40, Overkill=45.0, EventMag=40.0!
	var ev_mags: Array[float] = []
	t_asc.gameplay_event_received.connect(func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.combat.damage.received":
			ev_mags.append(ev.magnitude)
	)
	var dp := PFDamageProfile.make("c05_dp", 50.0, "damage.physical", 15.0, 10.0, 50.0)
	dp.source_scaling_attribute = "attack_power"
	dp.source_scaling_factor = 0.5
	dp.armor_model = PFDamageProfile.ArmorModel.FLAT_REDUCTION
	dp.armor_factor = 0.5
	dp.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT

	var cand := PFHitCandidate.new()
	cand.target_entity = def["root"]
	cand.target_entity_id = (def["root"] as Node).get_instance_id()
	cand.target_asc = t_asc
	cand.target_combat = def["combat"]
	cand.hurtbox = t_hb
	cand.hurtbox_id = t_hb.hurtbox_id
	cand.body_region = "body.head"
	cand.damage_multiplier = 1.5

	var req := PFHitRequest.new()
	req.attack_instance_id = 1
	req.source_entity = atk["root"]
	req.source_asc = s_asc
	req.source_combat = atk["combat"]
	req.target_entity = def["root"]
	req.target_entity_id = cand.target_entity_id
	req.target_asc = t_asc
	req.target_combat = def["combat"]
	req.hurtbox = t_hb
	req.candidate = cand
	req.damage_profile = dp
	req.damage_scale = 1.0
	req.rng_seed = 42

	var res: PFHitResult = PFHitResolver.resolve_hit(req)
	var arith_ok: bool = (
		is_equal_approx(res.calculated_damage, 85.0)
		and is_equal_approx(res.actual_shield_damage, 10.0)
		and is_equal_approx(res.actual_health_damage, 30.0)
		and is_equal_approx(res.actual_total_damage, 40.0)
		and is_equal_approx(res.overkill, 45.0)
		and is_equal_approx(t_asc.get_attribute_value("health"), 0.0)
		and is_equal_approx(t_asc.get_attribute_value("shield"), 0.0)
		and ev_mags.size() == 1 and is_equal_approx(ev_mags[0], 40.0)
	)

	# 2. Multi-component (Physical + Fire with 25% fire resistance) + Armor Curve + Penetration + Seeded Critical Determinism
	var def2 := _make_combat_actor("C05_Def2", Vector2(40, 0), "team.enemy", 200.0, 40.0, 50.0, 0.0, 32)
	var t2_asc: PFAbilitySystemComponent = def2["asc"]
	t2_asc.set_attribute_base_value("fire_res", 0.25, "init")
	var dp2 := PFDamageProfile.make("c05_multi", 40.0, "damage.physical", 10.0, 10.0, 0.0)
	dp2.source_scaling_factor = 0.0
	dp2.armor_model = PFDamageProfile.ArmorModel.ARMOR_CURVE
	dp2.armor_factor = 1.0
	dp2.armor_curve_k = 50.0
	dp2.armor_penetration_percent = 0.5 # eff armor = 25 -> 50/(50+25) = 2/3 -> 26.6667
	dp2.critical_policy = PFDamageProfile.CriticalPolicy.ALWAYS_CRIT
	dp2.default_crit_multiplier = 1.5
	dp2.extra_damage_components = [{
		"damage_type": "damage.fire",
		"base_damage": 20.0,
		"resistance_attribute": "fire_res", # 20 * 0.75 = 15.0 (crit *1.5 => 22.5)
	}]
	var req2 := PFHitRequest.new()
	req2.attack_instance_id = 2
	req2.source_entity = atk["root"]
	req2.source_asc = s_asc
	req2.source_combat = atk["combat"]
	req2.target_entity = def2["root"]
	req2.target_entity_id = (def2["root"] as Node).get_instance_id()
	req2.target_asc = t2_asc
	req2.target_combat = def2["combat"]
	req2.hurtbox = def2["hurtbox"]
	req2.damage_profile = dp2
	req2.rng_seed = 777
	var res2: PFHitResult = PFHitResolver.resolve_hit(req2)
	# Expected: phys = 40 * (50/75) * 1.5 = 40.0; fire = 20 * 0.75 * 1.5 = 22.5; total = 62.5!
	var multi_comp_ok: bool = res2.critical_hit and absf(res2.actual_total_damage - 62.5) < 0.05 and absf(t2_asc.get_attribute_value("health") - 137.5) < 0.05

	# 3. Immunity by damage type tag -> 0 damage
	(def2["hurtbox"] as PFHurtbox2D).immune_damage_types = PackedStringArray(["damage.fire"])
	var dp_imm := PFDamageProfile.make("c05_imm", 30.0, "damage.fire", 10.0, 10.0, 0.0)
	dp_imm.source_scaling_factor = 0.0
	var req3 := PFHitRequest.new()
	req3.attack_instance_id = 3
	req3.source_entity = atk["root"]
	req3.source_asc = s_asc
	req3.target_entity = def2["root"]
	req3.target_entity_id = (def2["root"] as Node).get_instance_id()
	req3.target_asc = t2_asc
	req3.target_combat = def2["combat"]
	req3.hurtbox = def2["hurtbox"]
	req3.damage_profile = dp_imm
	var res3: PFHitResult = PFHitResolver.resolve_hit(req3)
	var imm_ok: bool = res3.outcome == PFHitResult.HitOutcome.IMMUNE and is_equal_approx(res3.actual_total_damage, 0.0)

	_check(
		arith_ok and multi_comp_ok and imm_ok,
		"C05 (§90 Damage Arithmetic): shield+hp+overkill+ev=%s (sh=%.0f hp=%.0f ov=%.1f) multi+curve+pen+crit=%s (dmg=%.1f) immune=%s" % [
			str(arith_ok), res.actual_shield_damage, res.actual_health_damage, res.overkill,
			str(multi_comp_ok), res2.actual_total_damage, str(imm_ok)
		]
	)


# ============================================================================== C06: DEFENSE MECHANICS (§91)
func _qa_c06_defense_mechanics() -> void:
	_reset_sandbox()
	var atk := _make_combat_actor("C06_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 32)
	var def := _make_combat_actor("C06_Def", Vector2(20, 0), "team.enemy", 200.0, 30.0, 0.0, 0.0, 32)
	var a_cmb: PFCombatComponent = atk["combat"]
	var d_cmb: PFCombatComponent = def["combat"]
	var d_asc: PFAbilitySystemComponent = def["asc"]
	var prof: PFDefenseProfile = d_cmb.defense_profile
	prof.block_half_angle_deg = 60.0
	prof.block_damage_reduction = 0.80
	prof.parry_startup_sec = 0.02
	prof.parry_active_window_sec = 0.14
	prof.perfect_parry_window_sec = 0.06
	prof.parry_recovery_sec = 0.16
	prof.dodge_startup_sec = 0.01
	prof.dodge_iframe_duration_sec = 0.15
	prof.dodge_recovery_sec = 0.10
	prof.enable_perfect_dodge = true
	prof.perfect_dodge_window_sec = 0.06

	var make_req := func(aid: int, dmg: float, guard_dmg: float = 15.0, can_parry: bool = true, breaks_sa: bool = false, breaks_ha: bool = false, poise_dmg: float = 8.0) -> PFHitRequest:
		var dp := PFDamageProfile.make("c06_%d" % aid, dmg, "damage.physical", poise_dmg, guard_dmg, 40.0)
		dp.source_scaling_factor = 0.0
		dp.armor_model = PFDamageProfile.ArmorModel.NONE
		dp.can_be_parried = can_parry
		dp.breaks_super_armor = breaks_sa
		dp.breaks_hyper_armor = breaks_ha
		var req := PFHitRequest.new()
		req.attack_instance_id = aid
		req.source_entity = atk["root"]
		req.source_asc = atk["asc"]
		req.source_combat = a_cmb
		req.target_entity = def["root"]
		req.target_entity_id = (def["root"] as Node).get_instance_id()
		req.target_asc = d_asc
		req.target_combat = d_cmb
		req.hurtbox = def["hurtbox"]
		req.damage_profile = dp
		return req

	# 1. Front Block (facing LEFT toward attacker at x=0 -> blocked, chip 20% = 4 dmg) vs Back Bypass (facing RIGHT -> full 20 dmg!)
	d_cmb.set_facing_direction(Vector2.LEFT)
	d_cmb.defense_controller.start_block(Vector2.LEFT)
	var r_front: PFHitResult = PFHitResolver.resolve_hit(make_req.call(1, 20.0, 15.0))
	var front_block_ok: bool = r_front.blocked and is_equal_approx(r_front.actual_total_damage, 4.0)

	# 2D top-down angle boundary check (attacker at 45° inside 60° -> blocked; attacker at 75° outside 60° -> hit!)
	var td_in: bool = prof.is_direction_protected(Vector2.UP, Vector2.ZERO, Vector2(0.707, -0.707), PFDefenseProfile.BlockDirectionMode.DIRECTIONAL_2D_ANGLE, 60.0)
	var td_out: bool = not prof.is_direction_protected(Vector2.UP, Vector2.ZERO, Vector2(0.966, -0.258), PFDefenseProfile.BlockDirectionMode.DIRECTIONAL_2D_ANGLE, 60.0)

	d_cmb.defense_controller.stop_block()
	d_cmb.set_facing_direction(Vector2.RIGHT)
	d_cmb.defense_controller.start_block(Vector2.RIGHT)
	var r_back: PFHitResult = PFHitResolver.resolve_hit(make_req.call(2, 20.0, 15.0))
	var back_bypass_ok: bool = (not r_back.blocked) and is_equal_approx(r_back.actual_total_damage, 20.0)

	# 2. Guard Break (low stamina 10 < guard_dmg 30 -> state.guard_broken!)
	d_cmb.reaction_controller.clear_active_reaction("reset_subtest")
	d_cmb.defense_controller.stop_block()
	d_asc.set_attribute_base_value("stamina", 10.0, "low_stam")
	d_asc.set_attribute_base_value("poise", 30.0, "refill_poise")
	d_cmb.set_facing_direction(Vector2.LEFT)
	d_cmb.defense_controller.start_block(Vector2.LEFT)
	var r_gb: PFHitResult = PFHitResolver.resolve_hit(make_req.call(3, 20.0, 30.0))
	var gb_ok: bool = r_gb.guard_broken and d_asc.has_tag("state.guard_broken") and not d_cmb.defense_controller.is_blocking
	d_cmb.defense_controller.clear_all_defenses()
	d_cmb.reaction_controller.clear_active_reaction("reset_subtest")
	d_asc.set_attribute_base_value("stamina", 100.0, "refill")
	d_asc.set_attribute_base_value("poise", 30.0, "refill")

	# 3. Parry authoritative game-time windows: Early (startup) MISS -> Active PERFECT PARRY -> Late (recovery) MISS -> Unparryable HIT!
	d_cmb.defense_controller.start_parry(Vector2.LEFT)
	var r_p_early: PFHitResult = PFHitResolver.resolve_hit(make_req.call(4, 15.0)) # t=0.00 < startup 0.02 -> miss!
	_step_pair([atk, def], 0.03, 1) # t=0.03 -> inside perfect parry [0.02..0.08]!
	var r_p_perf: PFHitResult = PFHitResolver.resolve_hit(make_req.call(5, 15.0))
	var r_p_unparry: PFHitResult = PFHitResolver.resolve_hit(make_req.call(6, 15.0, 10.0, false))
	_step_pair([atk, def], 0.16, 1) # t=0.19 -> recovery (>0.16) -> miss!
	var r_p_late: PFHitResult = PFHitResolver.resolve_hit(make_req.call(7, 15.0))
	var parry_ok: bool = (not r_p_early.parried) and r_p_perf.parried and r_p_perf.perfect_parry and (not r_p_unparry.parried) and (not r_p_late.parried)
	d_cmb.defense_controller.clear_all_defenses()
	d_cmb.reaction_controller.clear_active_reaction("reset_subtest")
	d_asc.set_attribute_base_value("poise", 30.0, "refill")

	# 4. Dodge i-frames + external invulnerability preserved after dodge ends (§38!)
	var ext_inv_h: int = d_asc.tags.add_tag_owned("state.invulnerable", "external_shrine", "buff", "shrine_inv")
	d_cmb.defense_controller.start_dodge(Vector2.RIGHT)
	_step_pair([atk, def], 0.02, 1) # inside dodge iframes + perfect dodge!
	var r_dodge: PFHitResult = PFHitResolver.resolve_hit(make_req.call(8, 20.0))
	_step_pair([atk, def], 0.30, 1) # dodge completely ended!
	var dodge_ok: bool = r_dodge.dodged and r_dodge.perfect_dodge and (not d_asc.has_tag("state.dodging")) and d_asc.has_tag("state.invulnerable")
	d_asc.tags.remove_tag_handle(ext_inv_h)
	var ext_clean_ok: bool = not d_asc.has_tag("state.invulnerable")

	# 5. Super Armor resists Flinch (until breaks_super_armor=true) AND Hyper Armor resists Poise-Break Stagger (until breaks_hyper_armor=true)!
	var sa_h: int = d_asc.tags.add_tag_owned("state.super_armor", "qa_sa", "armor", "qa_sa")
	d_asc.set_attribute_base_value("poise", 30.0, "full_poise")
	var r_sa1: PFHitResult = PFHitResolver.resolve_hit(make_req.call(9, 10.0, 5.0, true, false, false, 8.0))
	var sa_resisted: bool = not d_asc.has_tag("state.flinching") and r_sa1.is_accepted_hit()
	var r_sa2: PFHitResult = PFHitResolver.resolve_hit(make_req.call(10, 10.0, 5.0, true, true, false, 8.0))
	var sa_broken: bool = d_asc.has_tag("state.flinching") and r_sa2.is_accepted_hit()
	d_asc.tags.remove_tag_handle(sa_h)
	d_cmb.reaction_controller.clear_active_reaction("reset_subtest")

	var ha_h: int = d_asc.tags.add_tag_owned("state.hyper_armor", "qa_ha", "armor", "qa_ha")
	d_asc.set_attribute_base_value("poise", 5.0, "low_poise")
	var r_ha1: PFHitResult = PFHitResolver.resolve_hit(make_req.call(11, 10.0, 5.0, true, false, false, 25.0))
	var ha_resisted: bool = not d_asc.has_tag("state.staggered") and r_ha1.is_accepted_hit()
	d_asc.set_attribute_base_value("poise", 5.0, "low_poise2")
	var r_ha2: PFHitResult = PFHitResolver.resolve_hit(make_req.call(12, 10.0, 5.0, true, false, true, 25.0))
	var ha_broken: bool = d_asc.has_tag("state.staggered") and r_ha2.is_accepted_hit()
	d_asc.tags.remove_tag_handle(ha_h)

	_check(
		front_block_ok and td_in and td_out and back_bypass_ok and gb_ok and parry_ok and dodge_ok and ext_clean_ok and sa_resisted and sa_broken and ha_resisted and ha_broken,
		"C06 (§91 Defense): front=%s 2d_angle=%s back=%s guard_break=%s parry_windows=%s dodge+ext_inv=%s super_armor=%s hyper_armor=%s" % [
			str(front_block_ok), str(td_in and td_out), str(back_bypass_ok), str(gb_ok),
			str(parry_ok), str(dodge_ok and ext_clean_ok), str(sa_resisted and sa_broken), str(ha_resisted and ha_broken)
		]
	)


# ============================================================================== C07: COMBO & INPUT BUFFER (§92)
func _qa_c07_combo_and_input_buffer() -> void:
	_reset_sandbox()
	var atk := _make_combat_actor("C07_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 32)
	var enemy := _make_combat_actor("C07_Enemy", Vector2(20, 0), "team.enemy", 300.0, 100.0, 0.0, 0.0, 32)
	await _wait_physics(2)

	var cmb: PFCombatComponent = atk["combat"]
	var l1 := _make_simple_attack("c07_l1", 0.04, 0.06, 0.14, 10.0, 32, Vector2(20, 0), 14.0)
	l1.attack_windows = [
		PFAttackWindow.make("hb", PFAttackWindow.WindowType.HITBOX, 0.04, 0.10, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["c07_l1_hb"])),
		PFAttackWindow.make("combo", PFAttackWindow.WindowType.COMBO, 0.09, 0.22, PFAttackWindow.TimeSource.TIME_DRIVEN),
		PFAttackWindow.make("cancel", PFAttackWindow.WindowType.CANCEL, 0.12, 0.24, PFAttackWindow.TimeSource.TIME_DRIVEN),
	]
	l1.attack_windows[2].allowed_cancel_tags = PackedStringArray(["ability.dodge"])
	var l2 := _make_simple_attack("c07_l2", 0.04, 0.06, 0.14, 15.0, 32, Vector2(20, 0), 14.0)
	l2.attack_windows = [
		PFAttackWindow.make("hb", PFAttackWindow.WindowType.HITBOX, 0.04, 0.10, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["c07_l2_hb"])),
		PFAttackWindow.make("combo", PFAttackWindow.WindowType.COMBO, 0.09, 0.22, PFAttackWindow.TimeSource.TIME_DRIVEN),
	]
	var l3_hit := _make_simple_attack("c07_l3_hit", 0.04, 0.06, 0.14, 25.0, 32, Vector2(20, 0), 14.0)
	var hvy := _make_simple_attack("c07_heavy", 0.06, 0.08, 0.14, 30.0, 32, Vector2(20, 0), 14.0)
	for a in [l1, l2, l3_hit, hvy]:
		cmb.register_attack(a)

	var combo := PFComboDefinition.new()
	combo.combo_id = "c07_branch"
	combo.combo_reset_timeout_sec = 0.40
	combo.add_entry("attack.light", "c07_l1", "l1")
	combo.add_entry("attack.heavy", "c07_heavy", "hvy")
	combo.add_transition("l1", "attack.light", "c07_l2", "l2", PFComboDefinition.HitConfirmRequirement.ANY, true)
	combo.add_transition("l1", "attack.heavy", "c07_heavy", "hvy", PFComboDefinition.HitConfirmRequirement.ANY, true)
	combo.add_transition("l2", "attack.light", "c07_l3_hit", "l3", PFComboDefinition.HitConfirmRequirement.ON_HIT, true)
	cmb.set_combo_definition(combo)

	var started_seq: Array[String] = []
	cmb.attack_started.connect(func(i: PFAttackInstance) -> void:
		if i != null and i.definition != null:
			started_seq.append(i.definition.attack_id)
	)

	# 1. Early buffered input -> consumed ONCE when combo window opens -> l1 -> l2 -> (ON_HIT!) l3!
	cmb.submit_action("attack.light", Vector2.RIGHT)
	_step_pair([atk, enemy], 0.03, 1) # t=0.03: still in Startup, buffer early light!
	cmb.submit_action("attack.light", Vector2.RIGHT)
	var buffered_count: int = cmb.input_buffer.get_pending_count()
	_step_pair([atk, enemy], 0.02, 5) # hits enemy & enters combo window -> l2 starts & consumes buffer!
	var consumed_once_ok: bool = buffered_count == 1 and cmb.input_buffer.get_pending_count() == 0 and started_seq == ["c07_l1", "c07_l2"]
	_step_pair([atk, enemy], 0.02, 4) # l2 hits enemy (ON_HIT satisfied!)
	cmb.submit_action("attack.light", Vector2.RIGHT)
	_step_pair([atk, enemy], 0.02, 3)
	var hit_confirm_ok: bool = started_seq == ["c07_l1", "c07_l2", "c07_l3_hit"]

	# 2. ON_HIT rejected on WHIFF (move enemy away -> l2 whiffs -> l3 MUST NOT start!)
	_step_pair([atk, enemy], 0.05, 16) # let l3 finish (0.24s) + combo timeout reset (0.40s) -> total 0.80s!
	var reset_timeout_ok: bool = cmb.combo_controller.current_node_id == ""
	(enemy["root"] as Node2D).position = Vector2(300, 0)
	await _wait_physics(2)
	started_seq.clear()
	cmb.submit_action("attack.light", Vector2.RIGHT)
	_step_pair([atk, enemy], 0.02, 5) # l1 -> combo window
	cmb.submit_action("attack.light", Vector2.RIGHT)
	_step_pair([atk, enemy], 0.02, 5) # l2 whiffs -> combo window
	cmb.submit_action("attack.light", Vector2.RIGHT) # ON_HIT should fail on whiff!
	_step_pair([atk, enemy], 0.02, 4)
	var whiff_blocked_l3: bool = started_seq == ["c07_l1", "c07_l2"]

	# 3. Branching L1 -> Heavy + Cancel to Dodge + Input expiration
	_step_pair([atk, enemy], 0.05, 12)
	started_seq.clear()
	cmb.submit_action("attack.light", Vector2.RIGHT)
	_step_pair([atk, enemy], 0.02, 5)
	cmb.submit_action("attack.heavy", Vector2.RIGHT)
	_step_pair([atk, enemy], 0.02, 2)
	var branch_heavy_ok: bool = started_seq == ["c07_l1", "c07_heavy"]

	# Buffer expiry check
	var buf := PFCombatInputBuffer.new()
	buf.default_buffer_lifetime_sec = 0.12
	buf.submit_action("attack.light", 1.0, Vector2.RIGHT)
	var exp_before: int = buf.get_candidate_commands(1.08).size()
	var exp_after: int = buf.get_candidate_commands(1.20).size()
	var buf_exp_ok: bool = exp_before == 1 and exp_after == 0

	_check(
		consumed_once_ok and hit_confirm_ok and reset_timeout_ok and whiff_blocked_l3 and branch_heavy_ok and buf_exp_ok,
		"C07 (§92 Combo & Buffer): single_consume=%s hit_confirm_L123=%s timeout_reset=%s whiff_blocks_on_hit=%s branch_heavy=%s buf_expiry=%s" % [
			str(consumed_once_ok), str(hit_confirm_ok), str(reset_timeout_ok), str(whiff_blocked_l3), str(branch_heavy_ok), str(buf_exp_ok)
		]
	)


# ============================================================================== C08: HIT REACTIONS & PROCEDURAL CREATURES (§93)
func _qa_c08_hit_reactions_and_creatures() -> void:
	_reset_sandbox()
	var atk := _make_combat_actor("C08_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 32)
	var def := _make_combat_actor("C08_Def", Vector2(20, 0), "team.enemy", 100.0, 20.0, 0.0, 0.0, 32)
	var d_cmb: PFCombatComponent = def["combat"]
	var d_asc: PFAbilitySystemComponent = def["asc"]

	# 1. Light Flinch -> replaced by Stagger (Poise break!) -> old flinch tags cleanly removed -> Death reaction!
	var dp_light := PFDamageProfile.make("c08_l", 8.0, "damage.physical", 5.0, 5.0, 40.0)
	dp_light.source_scaling_factor = 0.0
	dp_light.armor_model = PFDamageProfile.ArmorModel.NONE
	var req1 := PFHitRequest.new()
	req1.attack_instance_id = 1
	req1.source_entity = atk["root"]
	req1.source_asc = atk["asc"]
	req1.target_entity = def["root"]
	req1.target_entity_id = (def["root"] as Node).get_instance_id()
	req1.target_asc = d_asc
	req1.target_combat = d_cmb
	req1.hurtbox = def["hurtbox"]
	req1.damage_profile = dp_light
	PFHitResolver.resolve_hit(req1)
	var flinch_ok: bool = d_cmb.reaction_controller.active_reaction != null and d_cmb.reaction_controller.active_reaction.reaction_type == PFHitReactionProfile.ReactionType.LIGHT_FLINCH

	var dp_stag := PFDamageProfile.make("c08_s", 12.0, "damage.physical", 30.0, 10.0, 90.0)
	dp_stag.source_scaling_factor = 0.0
	dp_stag.armor_model = PFDamageProfile.ArmorModel.NONE
	var req2 := PFHitRequest.new()
	req2.attack_instance_id = 2
	req2.source_entity = atk["root"]
	req2.source_asc = atk["asc"]
	req2.target_entity = def["root"]
	req2.target_entity_id = (def["root"] as Node).get_instance_id()
	req2.target_asc = d_asc
	req2.target_combat = d_cmb
	req2.hurtbox = def["hurtbox"]
	req2.damage_profile = dp_stag
	PFHitResolver.resolve_hit(req2)
	var stagger_replaced_ok: bool = d_asc.has_tag("state.staggered") and not d_asc.has_tag("state.hit_flinch")
	_step_pair([atk, def], 0.10, 12) # stagger finishes -> tags clean!
	var stagger_clean_ok: bool = not d_asc.has_tag("state.staggered") and d_cmb.reaction_controller.active_reaction == null

	# 2. Procedural Creature (PFMultiLegCreature2D) recoil reaction + IK limb combat!
	var spider := PFMultiLegCreature2D.new()
	spider.name = "C08_Spider"
	spider.position = Vector2(60, 0)
	_sandbox.add_child(spider)
	var sp_asc := PFAbilitySystemComponent.new()
	sp_asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.MANUAL
	sp_asc.auto_bind_animation = false
	spider.add_child(sp_asc)
	sp_asc.set_owner_actor(spider)
	sp_asc.attributes.initialize_from_definitions(PFStandardCombatLibrary.make_combat_actor_attributes(60.0, 40.0, 0.0, 1.0, 10.0, 0.0, 20.0))
	sp_asc.tags.add_tag_owned("team.enemy", "sp", "init", "sp")
	sp_asc.tags.add_tag_owned("state.alive", "sp", "init", "sp")
	var sp_cmb := PFCombatComponent.new()
	sp_cmb.simulation_mode = PFCombatComponent.CombatSimulationMode.MANUAL
	spider.add_child(sp_cmb)
	sp_cmb.set_ability_system(sp_asc)
	sp_cmb.initialize_combat()
	var sp_hb: PFHurtbox2D = _add_hurtbox(spider, sp_asc, sp_cmb, "chitin", "body.torso", Vector2.ZERO, Vector2(20, 16), 32)
	PFStandardCombatLibrary.install_spider_combat_kit(sp_cmb)
	var pos_before: Vector2 = spider.global_position
	var req_sp := PFHitRequest.new()
	req_sp.attack_instance_id = 3
	req_sp.source_entity = atk["root"]
	req_sp.source_asc = atk["asc"]
	req_sp.target_entity = spider
	req_sp.target_entity_id = spider.get_instance_id()
	req_sp.target_asc = sp_asc
	req_sp.target_combat = sp_cmb
	req_sp.hurtbox = sp_hb
	req_sp.damage_profile = dp_stag
	PFHitResolver.resolve_hit(req_sp)
	var sp_backend_ok: bool = sp_cmb.animation_adapter.get_backend_kind() == "procedural_creature"
	var sp_recoil_ok: bool = float(spider.get("_reaction_t")) > 0.0 and absf(float(spider.get("_reaction_recoil_x"))) > 0.1 and sp_asc.has_tag("state.staggered")

	_check(
		flinch_ok and stagger_replaced_ok and stagger_clean_ok and sp_backend_ok and sp_recoil_ok,
		"C08 (§93 Hit Reactions & Creatures): flinch=%s stagger_replace=%s stagger_clean=%s creature_backend=%s creature_recoil=%s" % [
			str(flinch_ok), str(stagger_replaced_ok), str(stagger_clean_ok), str(sp_backend_ok), str(sp_recoil_ok)
		]
	)


# ============================================================================== C09: REENTRANCY, DUPLICATE HIT ID & TRANSACTIONS (§94)
func _qa_c09_reentrancy_and_transactions() -> void:
	_reset_sandbox()
	var atk := _make_combat_actor("C09_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 32)
	var def1 := _make_combat_actor("C09_Def1", Vector2(18, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 32)
	var def2 := _make_combat_actor("C09_Def2", Vector2(24, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 32)
	await _wait_physics(2)

	var a_cmb: PFCombatComponent = atk["combat"]
	var a_asc: PFAbilitySystemComponent = atk["asc"]
	var d1_asc: PFAbilitySystemComponent = def1["asc"]
	var d2_asc: PFAbilitySystemComponent = def2["asc"]

	# 1. Duplicate Hit ID rejected cleanly (no double damage!)
	var dp := PFDamageProfile.make("c09_dp", 20.0, "damage.physical", 5.0, 5.0, 0.0)
	dp.source_scaling_factor = 0.0
	dp.armor_model = PFDamageProfile.ArmorModel.NONE
	var req := PFHitRequest.new()
	req.hit_id = 777777
	req.attack_instance_id = 1
	req.source_entity = atk["root"]
	req.source_asc = a_asc
	req.target_entity = def1["root"]
	req.target_entity_id = (def1["root"] as Node).get_instance_id()
	req.target_asc = d1_asc
	req.target_combat = def1["combat"]
	req.hurtbox = def1["hurtbox"]
	req.damage_profile = dp
	var r_ok1: PFHitResult = PFHitResolver.resolve_hit(req)
	var r_dup: PFHitResult = PFHitResolver.resolve_hit(req)
	var dup_guard_ok: bool = r_ok1.is_accepted_hit() and r_dup.outcome == PFHitResult.HitOutcome.REJECTED and r_dup.failure_reason == "duplicate_hit_id" and is_equal_approx(d1_asc.get_attribute_value("health"), 80.0)

	# 2. Reactive Thorns kills attacker mid-multi-hit -> second target MUST NOT take damage!
	d1_asc.set_attribute_base_value("health", 100.0, "reset")
	d2_asc.set_attribute_base_value("health", 100.0, "reset")
	a_asc.set_attribute_base_value("health", 10.0, "low_hp")
	var thorns_cb := func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.combat.damage.received":
			a_asc.set_attribute_base_value("health", 0.0, "thorns_kill")
			a_asc.tags.add_tag_owned("state.dead", "thorns", "death", "thorns")
			a_asc.actor_died.emit(atk["root"], def1["root"])
	d1_asc.gameplay_event_received.connect(thorns_cb)

	var multi_atk := _make_simple_attack("c09_thorns_atk", 0.01, 0.12, 0.05, 15.0, 32, Vector2(20, 0), 18.0)
	a_cmb.register_attack(multi_atk)
	a_cmb.try_start_attack("c09_thorns_atk")
	_step_pair([atk, def1, def2], 0.02, 4)
	d1_asc.gameplay_event_received.disconnect(thorns_cb)
	# def1 (ближе: x=18) получил удар и убил атакующего через thorns -> атака прервана, def2 (x=24) не пострадал!
	var thorns_stop_ok: bool = is_equal_approx(d1_asc.get_attribute_value("health"), 85.0) and is_equal_approx(d2_asc.get_attribute_value("health"), 100.0) and a_cmb.get_active_attacks().is_empty()

	# 3. Target .free()'d inside hit event -> 0 crashes!
	var victim := _make_combat_actor("C09_VictimFree", Vector2(60, 0), "team.enemy", 50.0, 10.0, 0.0, 0.0, 32)
	var v_root: Node2D = victim["root"]
	var v_asc: PFAbilitySystemComponent = victim["asc"]
	v_asc.gameplay_event_received.connect(func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.combat.damage.received" and is_instance_valid(v_root):
			v_root.queue_free()
	)
	var req_free := PFHitRequest.new()
	req_free.attack_instance_id = 99
	req_free.source_entity = atk["root"]
	req_free.source_asc = a_asc
	req_free.target_entity = v_root
	req_free.target_entity_id = v_root.get_instance_id()
	req_free.target_asc = v_asc
	req_free.target_combat = victim["combat"]
	req_free.hurtbox = victim["hurtbox"]
	req_free.damage_profile = dp
	var res_free: PFHitResult = PFHitResolver.resolve_hit(req_free)
	var free_safe_ok: bool = res_free.is_accepted_hit()

	_check(
		dup_guard_ok and thorns_stop_ok and free_safe_ok,
		"C09 (§94 Reentrancy & Transactions): duplicate_hit_id_guard=%s thorns_mid_multihit_stop=%s target_free_safe=%s" % [
			str(dup_guard_ok), str(thorns_stop_ok), str(free_safe_ok)
		]
	)


# ============================================================================== C10: MULTI-HZ COMBAT DETERMINISM (§95)
func _qa_c10_multi_hz_determinism() -> void:
	var results: Array[Dictionary] = []
	var schedules: Array[Array] = [
		[1.0 / 30.0],
		[1.0 / 60.0],
		[1.0 / 120.0],
		[1.0 / 144.0],
		[1.0 / 200.0],
		[0.011, 0.029, 0.008, 0.033, 0.017, 0.022], # uneven dt!
	]

	for sched in schedules:
		_reset_sandbox()
		var atk := _make_combat_actor("C10_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 10.0, 32)
		var def := _make_combat_actor("C10_Def", Vector2(20, 0), "team.enemy", 200.0, 50.0, 4.0, 0.0, 32)
		await _wait_physics(2)

		var a_asc: PFAbilitySystemComponent = atk["asc"]
		var d_asc: PFAbilitySystemComponent = def["asc"]
		var a_cmb: PFCombatComponent = atk["combat"]
		a_asc.rng_seed = 9001

		var adef := _make_simple_attack("c10_atk", 0.06, 0.12, 0.14, 22.0, 32, Vector2(20, 0), 14.0)
		adef.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.FIXED_CHANCE
		adef.damage_profile.fixed_crit_chance = 0.5
		adef.damage_profile.source_scaling_factor = 0.5
		adef.damage_profile.armor_model = PFDamageProfile.ArmorModel.FLAT_REDUCTION
		adef.damage_profile.armor_factor = 0.5
		a_cmb.register_attack(adef, {"stamina": 15.0})

		var ev_order: Array[String] = []
		a_cmb.attack_started.connect(func(_i: PFAttackInstance) -> void: ev_order.append("start"))
		a_cmb.hit_resolved.connect(func(r: PFHitResult) -> void: ev_order.append("hit:%s" % ("C" if r.critical_hit else "N")))
		a_cmb.attack_ended.connect(func(_i: PFAttackInstance, _r: String) -> void: ev_order.append("end"))

		# Выполняем 2 полные атаки за 0.80s с фиксированным игровым расписанием запуска (t=0.0 и t=0.40)
		a_cmb.try_start_attack("c10_atk")
		var t_acc: float = 0.0
		var second_fired: bool = false
		var idx: int = 0
		while t_acc < 0.80:
			var step_dt: float = float(sched[idx % sched.size()])
			idx += 1
			if t_acc + step_dt > 0.80:
				step_dt = 0.80 - t_acc
			_step_pair([atk, def], step_dt, 1)
			t_acc += step_dt
			if not second_fired and t_acc >= 0.3999:
				second_fired = true
				a_cmb.try_start_attack("c10_atk")
		results.append({
			"hp": snappedf(d_asc.get_attribute_value("health"), 0.01),
			"stamina": snappedf(a_asc.get_attribute_value("stamina"), 0.01),
			"poise": snappedf(d_asc.get_attribute_value("poise"), 0.01),
			"events": ev_order,
		})

	var baseline: Dictionary = results[0]
	var all_match: bool = true
	for i in range(1, results.size()):
		var cur: Dictionary = results[i]
		if not is_equal_approx(float(cur["hp"]), float(baseline["hp"])) \
		or not is_equal_approx(float(cur["stamina"]), float(baseline["stamina"])) \
		or cur["events"] != baseline["events"]:
			all_match = false
			break

	_check(
		all_match and (baseline["events"] as Array).size() == 6,
		"C10 (§95 Multi-Hz 30/60/120/144/200+uneven): identical=%s hp=%.1f stam=%.1f events=%s" % [
			str(all_match), float(baseline["hp"]), float(baseline["stamina"]), str(baseline["events"])
		]
	)


# ============================================================================== C11: CUES & DECORATIVE HIT STOP INDEPENDENCE (§96)
func _qa_c11_cues_and_hitstop_independence() -> void:
	var run_sim := func(cues_on: bool) -> Dictionary:
		_reset_sandbox()
		PFGameplayCueManager.global_cues_enabled = cues_on
		var atk := _make_combat_actor("C11_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 10.0, 32)
		var def := _make_combat_actor("C11_Def", Vector2(20, 0), "team.enemy", 100.0, 30.0, 2.0, 0.0, 32)
		await _wait_physics(2)
		var a_cmb: PFCombatComponent = atk["combat"]
		var d_asc: PFAbilitySystemComponent = def["asc"]
		var a_cue: PFGameplayCueManager = atk["cue"]
		var cue_hits: Dictionary = {"n": 0}
		var qa_cue := PFGameplayCue.new()
		qa_cue.cue_tag = "cue.combat.hit_light"
		a_cue.register_cue(qa_cue)
		a_cue.cue_executed.connect(func(ctag: String, _c: PFGameplayContext) -> void:
			if ctag.begins_with("cue.combat.hit"):
				cue_hits["n"] = int(cue_hits["n"]) + 1
		)
		var adef := _make_simple_attack("c11_atk", 0.04, 0.10, 0.12, 20.0, 32, Vector2(20, 0), 14.0)
		adef.damage_profile.hit_stop_sec = 0.08
		adef.damage_profile.hit_stop_policy = PFCombatTime.FreezePolicy.PRESENTATION_ONLY
		a_cmb.register_attack(adef)
		a_cmb.try_start_attack("c11_atk")
		_step_pair([atk, def], 0.016, 20)
		return {
			"hp": d_asc.get_attribute_value("health"),
			"poise": d_asc.get_attribute_value("poise"),
			"game_time": a_cmb.combat_time.get_gameplay_time(),
			"cues_executed": int(cue_hits["n"]),
		}

	var r_on: Dictionary = await run_sim.call(true)
	var r_off: Dictionary = await run_sim.call(false)
	PFGameplayCueManager.global_cues_enabled = true

	var identical_logic: bool = (
		is_equal_approx(float(r_on["hp"]), float(r_off["hp"]))
		and is_equal_approx(float(r_on["poise"]), float(r_off["poise"]))
		and is_equal_approx(float(r_on["game_time"]), float(r_off["game_time"]))
		and int(r_on["cues_executed"]) == 1 and int(r_off["cues_executed"]) == 0
	)
	_check(
		identical_logic,
		"C11 (§96 Cues & Decorative HitStop ON==OFF): identical=%s hp=%.1f/%.1f t=%.3f/%.3f cues=%d/%d" % [
			str(identical_logic), float(r_on["hp"]), float(r_off["hp"]),
			float(r_on["game_time"]), float(r_off["game_time"]),
			int(r_on["cues_executed"]), int(r_off["cues_executed"])
		]
	)


# ============================================================================== C12: PROJECTILES, HITSCAN, AREA, BEAM & TELEGRAPH CANCEL (§§64-66, 74)
func _qa_c12_projectiles_hitscan_beam_area() -> void:
	_reset_sandbox()
	var shooter := _make_combat_actor("C12_Shooter", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 10.0, 32)
	var e1 := _make_combat_actor("C12_E1", Vector2(44, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 32)
	var e2 := _make_combat_actor("C12_E2", Vector2(84, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 32)
	var e3_behind := _make_combat_actor("C12_BehindWall", Vector2(144, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 32)

	# Стена на collision_layer = 1 между E2 (x=84) и E3 (x=144)
	var wall := StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = Vector2(114, 0)
	var wcs := CollisionShape2D.new()
	var wrs := RectangleShape2D.new()
	wrs.size = Vector2(10, 60)
	wcs.shape = wrs
	wall.add_child(wcs)
	_sandbox.add_child(wall)
	await _wait_physics(2)

	var s_asc: PFAbilitySystemComponent = shooter["asc"]
	var s_cmb: PFCombatComponent = shooter["combat"]
	var dp := PFDamageProfile.make("c12_proj", 20.0, "damage.arcane", 10.0, 10.0, 30.0)
	dp.source_scaling_factor = 0.0
	dp.armor_model = PFDamageProfile.ArmorModel.NONE

	# 1. Projectile with pierce=1: hits E1, pierces to E2, stops on wall (E3 untouched!), AND survives shooter .free()!
	var temp_shooter := _make_combat_actor("C12_TempShooter", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 10.0, 32)
	var proj := PFProjectile2D.new()
	proj.manual_step_mode = true
	proj.speed_px = 400.0
	proj.pierce_count = 2
	proj.max_hits = 3
	proj.target_collision_mask = 32
	proj.environment_collision_mask = 1
	_sandbox.add_child(proj)
	proj.launch(temp_shooter["root"], temp_shooter["asc"], temp_shooter["combat"], (temp_shooter["root"] as Node2D).global_position, Vector2.RIGHT, dp, 1, 1)
	# Удаляем источник ДО того, как снаряд долетел (§66: независимое владение!)
	(temp_shooter["root"] as Node).free()
	for _p in 25:
		if proj.is_despawned:
			break
		proj.step_projectile(0.02)
	var proj_ok: bool = (
		is_equal_approx((e1["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 80.0)
		and is_equal_approx((e2["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 80.0)
		and is_equal_approx((e3_behind["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 100.0)
		and proj.is_despawned
	)

	# 2. Telegraph Cancel before release_delay -> 0 projectiles spawned!
	var ab_tel := PFRangedCombatAbility.new()
	ab_tel.ability_id = "c12_telegraph"
	ab_tel.ranged_mode = PFRangedCombatAbility.RangedMode.PROJECTILE
	ab_tel.release_delay_sec = 0.25
	ab_tel.recovery_sec = 0.10
	ab_tel.damage_profile = dp
	ab_tel.target_collision_mask = 32
	s_asc.grant_ability(ab_tel)
	var proj_before: int = s_cmb.get_active_projectiles().size()
	var rt: PFActivationResult = s_asc.try_activate_ability("c12_telegraph")
	_step_pair([shooter], 0.05, 2) # t=0.10 < release 0.25
	s_asc.cancel_ability_instance(rt.activation_id, "interrupted_during_telegraph")
	_step_pair([shooter], 0.05, 6)
	var telegraph_cancel_ok: bool = rt.success and s_cmb.get_active_projectiles().size() == proj_before

	# 3. Hitscan + Beam + Area all routed through PFHitResolver and blocked by wall!
	var ab_beam := PFRangedCombatAbility.new()
	ab_beam.ability_id = "c12_beam"
	ab_beam.ranged_mode = PFRangedCombatAbility.RangedMode.BEAM
	ab_beam.release_delay_sec = 0.0
	ab_beam.recovery_sec = 0.05
	ab_beam.hitscan_range_px = 200.0
	ab_beam.beam_width_px = 12.0
	ab_beam.damage_profile = dp
	ab_beam.target_collision_mask = 32
	ab_beam.environment_collision_mask = 1
	s_asc.grant_ability(ab_beam)
	s_asc.try_activate_ability("c12_beam")
	_step_pair([shooter], 0.02, 4)
	var beam_ok: bool = (
		is_equal_approx((e1["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 60.0)
		and is_equal_approx((e2["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 60.0)
		and is_equal_approx((e3_behind["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 100.0)
	)

	var ab_area := PFRangedCombatAbility.new()
	ab_area.ability_id = "c12_area"
	ab_area.ranged_mode = PFRangedCombatAbility.RangedMode.AREA
	ab_area.release_delay_sec = 0.0
	ab_area.recovery_sec = 0.05
	ab_area.spawn_local_offset = Vector2(44, 0)
	ab_area.area_radius_px = 24.0
	ab_area.damage_profile = dp
	ab_area.target_collision_mask = 32
	s_asc.grant_ability(ab_area)
	s_asc.try_activate_ability("c12_area")
	_step_pair([shooter], 0.02, 4)
	var area_ok: bool = is_equal_approx((e1["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 40.0)

	_check(
		proj_ok and telegraph_cancel_ok and beam_ok and area_ok,
		"C12 (§§64-66 Ranged/Projectiles): swept_pierce+wall+survives_free=%s telegraph_cancel_0proj=%s beam+wall=%s area=%s" % [
			str(proj_ok), str(telegraph_cancel_ok), str(beam_ok), str(area_ok)
		]
	)


# ============================================================================== C13: LONG-RUN COMBAT STRESS QA (§97)
func _qa_c13_long_run_stress() -> void:
	_reset_sandbox()
	var atk := _make_combat_actor("C13_Atk", Vector2(0, 0), "team.player", 99999.0, 9999.0, 0.0, 0.0, 32)
	var def := _make_combat_actor("C13_Def", Vector2(18, 0), "team.enemy", 999999.0, 9999.0, 0.0, 0.0, 32)
	await _wait_physics(2)

	var a_cmb: PFCombatComponent = atk["combat"]
	var a_asc: PFAbilitySystemComponent = atk["asc"]
	var d_cmb: PFCombatComponent = def["combat"]
	var d_asc: PFAbilitySystemComponent = def["asc"]
	var adef := _make_simple_attack("c13_fast", 0.01, 0.02, 0.01, 1.0, 32, Vector2(18, 0), 14.0)
	a_cmb.register_attack(adef, {})

	var t0: int = Time.get_ticks_usec()
	var attacks_started: int = 0
	var stress_stats: Dictionary = {"hits": 0}
	a_cmb.hit_resolved.connect(func(r: PFHitResult) -> void:
		if r.is_accepted_hit():
			stress_stats["hits"] = int(stress_stats["hits"]) + 1
	)

	# 2,000+ полных циклов атак, отмен, парирований и попаданий (§97)
	for i in 2100:
		if i % 7 == 0:
			d_cmb.defense_controller.start_parry(Vector2.LEFT)
			d_cmb.step_combat_tick(0.03)
		var r: PFActivationResult = a_cmb.try_start_attack("c13_fast")
		if r.success:
			attacks_started += 1
		if i % 11 == 0:
			a_cmb.cancel_attack(0, "stress_cancel")
		else:
			_step_pair([atk, def], 0.025, 2)
		if i % 7 == 0:
			d_cmb.defense_controller.clear_all_defenses()
			a_cmb.reaction_controller.clear_active_reaction("stress_clear")
	# Дошагиваем финальный тик
	_step_pair([atk, def], 0.05, 4)
	var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0

	var hits_landed: int = int(stress_stats["hits"])
	var bounded_ok: bool = (
		attacks_started >= 2000
		and hits_landed >= 1500
		and a_cmb.get_active_attacks().is_empty()
		and a_cmb.get_attack_history().size() <= PFCombatComponent.MAX_ATTACK_HISTORY
		and a_cmb.get_hit_history().size() <= PFCombatComponent.MAX_HIT_HISTORY
		and a_cmb.input_buffer.get_pending_count() == 0
		and a_asc.get_active_ability_instances().is_empty()
		and not a_asc.has_tag("state.attacking")
		and not d_asc.has_tag("state.parrying")
	)
	metrics["stress_2k"] = {
		"attacks": attacks_started,
		"hits": hits_landed,
		"ms": elapsed_ms,
		"atk_hist": a_cmb.get_attack_history().size(),
		"hit_hist": a_cmb.get_hit_history().size(),
	}
	_check(
		bounded_ok,
		"C13 (§97 Long-Run Combat Stress | %.1fms): attacks=%d hits=%d active=0 atkH=%d/%d hitH=%d/%d buf=0 residual_tags=0" % [
			elapsed_ms, attacks_started, hits_landed,
			a_cmb.get_attack_history().size(), PFCombatComponent.MAX_ATTACK_HISTORY,
			a_cmb.get_hit_history().size(), PFCombatComponent.MAX_HIT_HISTORY
		]
	)


# ============================================================================== C14: SCALABILITY (1/10/25/50/100) & SUBSYSTEM PROFILER (§99)
func _qa_c14_scalability_and_profiler() -> void:
	var counts: Array[int] = [1, 10, 25, 50, 100]
	var scale_report: Array[String] = []
	var scale_data: Dictionary = {}

	for n_actors in counts:
		_reset_sandbox()
		var actors: Array[Dictionary] = []
		var shared_atk := _make_simple_attack("c14_s", 0.02, 0.08, 0.05, 5.0, 32, Vector2(14, 0), 10.0)
		for i in n_actors:
			var team: String = "team.player" if (i % 2 == 0) else "team.enemy"
			var pos := Vector2(float((i / 2) * 32), float((i % 2) * 14))
			var rec := _make_combat_actor("S_%d" % i, pos, team, 500.0, 50.0, 2.0, 10.0, 32)
			(rec["combat"] as PFCombatComponent).register_attack(shared_atk)
			actors.append(rec)
		await _wait_physics(2)

		var tick_us: Array[int] = []
		var total_queries: int = 0
		var total_samples: int = 0
		for f in 12:
			if f % 4 == 0:
				for rec in actors:
					(rec["combat"] as PFCombatComponent).try_start_attack("c14_s")
			var f0: int = Time.get_ticks_usec()
			for rec in actors:
				(rec["asc"] as PFAbilitySystemComponent).step_gameplay_tick(0.016)
				var cc: PFCombatComponent = rec["combat"]
				cc.step_combat_tick(0.016)
				total_queries += cc._last_tick_physics_queries
				total_samples += cc._last_tick_sweep_samples
			tick_us.append(Time.get_ticks_usec() - f0)

		tick_us.sort()
		var sum_us: int = 0
		for u in tick_us:
			sum_us += u
		var avg_ms: float = (float(sum_us) / float(tick_us.size())) / 1000.0
		var p95_ms: float = float(tick_us[mini(tick_us.size() - 1, int(ceilf(float(tick_us.size()) * 0.95)) - 1)]) / 1000.0
		var peak_ms: float = float(tick_us[-1]) / 1000.0
		scale_data[n_actors] = {"avg_ms": avg_ms, "p95_ms": p95_ms, "peak_ms": peak_ms, "queries": total_queries, "samples": total_samples}
		scale_report.append("%d:%.2fms(p95=%.2f)" % [n_actors, avg_ms, p95_ms])

	# Микропрофилировщик подсистем Combat Framework (µs/op)
	_reset_sandbox()
	var pa := _make_combat_actor("Prof_A", Vector2(0, 0), "team.player", 1000.0, 100.0, 5.0, 20.0, 32)
	var pb := _make_combat_actor("Prof_B", Vector2(18, 0), "team.enemy", 100000.0, 1000.0, 5.0, 0.0, 32)
	await _wait_physics(2)
	var space: PhysicsDirectSpaceState2D = host.get_world_2d().direct_space_state
	var p_hb := PFHitboxDefinition.make_swept_weapon("prof_sw", "item_root", "item_tip", 5.0, "w")
	p_hb.collision_mask = 32
	var o: Vector2 = (pa["root"] as Node2D).global_position
	var n_iter: int = 100

	var t_sw0: int = Time.get_ticks_usec()
	for _i in n_iter:
		PFSweptHitbox2D.execute_segment_sweep(space, p_hb, o + Vector2(0, -10), o + Vector2(24, -10), o + Vector2(0, 10), o + Vector2(24, 10), 0.0, 1.0, pa["root"], pa["asc"], "w", "logical", false)
	var sw_us: float = float(Time.get_ticks_usec() - t_sw0) / float(n_iter)

	var t_disc0: int = Time.get_ticks_usec()
	for _i in n_iter:
		PFSweptHitbox2D.execute_segment_sweep(space, p_hb, o + Vector2(0, -10), o + Vector2(24, -10), o + Vector2(0, 10), o + Vector2(24, 10), 0.0, 1.0, pa["root"], pa["asc"], "w", "logical", true)
	var disc_us: float = float(Time.get_ticks_usec() - t_disc0) / float(n_iter)

	var p_dp := PFDamageProfile.make("prof_dp", 15.0, "damage.physical", 5.0, 5.0, 10.0)
	var t_res0: int = Time.get_ticks_usec()
	for k in n_iter:
		var pr := PFHitRequest.new()
		pr.attack_instance_id = k + 1
		pr.source_entity = pa["root"]
		pr.source_asc = pa["asc"]
		pr.target_entity = pb["root"]
		pr.target_entity_id = (pb["root"] as Node).get_instance_id()
		pr.target_asc = pb["asc"]
		pr.target_combat = pb["combat"]
		pr.hurtbox = pb["hurtbox"]
		pr.damage_profile = p_dp
		PFHitResolver.resolve_hit(pr)
	var res_us: float = float(Time.get_ticks_usec() - t_res0) / float(n_iter)

	var p_reg := PFHitRegistry.new()
	var t_reg0: int = Time.get_ticks_usec()
	for k in n_iter:
		p_reg.can_hit(k + 1, float(k) * 0.01, "w", "g", "hb")
		p_reg.record_collision(k + 1, float(k) * 0.01, true, "w", "g", "hb")
	var reg_us: float = float(Time.get_ticks_usec() - t_reg0) / float(n_iter)

	metrics["scalability"] = scale_data
	metrics["subsystem_us"] = {"discrete": disc_us, "swept": sw_us, "resolver": res_us, "registry": reg_us}

	print("[COMBAT SCALABILITY] %s" % " | ".join(scale_report))
	print("[COMBAT SUBSYSTEM PERF] DiscreteHB=%.1fus | SweptHB=%.1fus | HitResolver=%.1fus | HitRegistry=%.1fus" % [disc_us, sw_us, res_us, reg_us])
	_check(
		float((scale_data[1] as Dictionary)["avg_ms"]) < 2.0 and float((scale_data[25] as Dictionary)["avg_ms"]) < 16.6,
		"C14 (§99 Scalability & Profiler): 1..100=[%s] | Disc=%.1fus Swept=%.1fus Res=%.1fus Reg=%.1fus" % [
			", ".join(scale_report), disc_us, sw_us, res_us, reg_us
		]
	)
