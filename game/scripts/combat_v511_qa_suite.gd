extends RefCounted
## Pixel Forge v5.1.1 — Combat Accuracy & Lifecycle Hardening QA Suite (C16–C27, §§68–85, §94).
##
## Покрывает без ослабления проверок:
## - C16: Rotating Arc Conservative Broad Phase (0 decoy objects!) & Honest Sampling Semantics (§§1-7, 68-69)
## - C17: Relative Motion & Moving Hurtboxes — все 11 сценариев + 4 формы Circle/Capsule/Rectangle/Segment (§§8-12, 70)
## - C18: Attack Lifecycle Finalization, Final-Tick Hit & Single-Tick Short Attacks (§§13-15, 71)
## - C19: Animation-Event-Driven Windows (multi-open/close, strict Playback ID, deferred complete, event geometry, §§16-20, 72)
## - C20: Defense Timing & Half-Open [start, end) Boundaries + Dodge vs External Invulnerability (§§21-24, 73)
## - C21: Ownership, Reentrancy, Reservations, Stale Replay >512, Overlapping Hitboxes & Composite Tokens (§§25-29, 37-41, 74)
## - C22: Damage Math (Shield 0.5/1.0/2.0, Full Block min_damage=0, Multi-comp Immunity, Custom FORMULA_ONLY/NaN, Chip Events, On-Hit Lethal, §§42-49, 75)
## - C23: PFCombatCoordinator2D & Scene Tree Order Independence (A-before-B == B-before-A, §§30-35, 76)
## - C24: Safe Action Replacement, Reentrant Input Buffer, Mid-Tick Attack, Charge Remainder, Projectile Wall/Lifetime, Hit Stop Gating (§§50-57, 77)
## - C25: Multi-Hz (30/60/120/144/200+uneven+large) & 10,000-Op Long-Run Stress (§§78, 80)
## - C26: Coordinated Performance Benchmark (1/10/25/50/100) + Studio Contract & Zero-Side-Effect Preview (§§81-85)
## - C27: Full End-to-End §94 Scenario (GAS -> Event Window -> Relative Motion -> Contact Time Parry -> Reactive Interrupt -> Trace)

var host: Node2D = null
var check_cb: Callable = Callable()
var _sandbox: Node2D = null
var metrics: Dictionary = {}


func _init(p_host: Node2D, p_check_cb: Callable) -> void:
	host = p_host
	check_cb = p_check_cb


func _check(cond: bool, msg: String) -> void:
	if check_cb.is_valid():
		check_cb.call(cond, msg)


func _reset_sandbox() -> void:
	if _sandbox != null and is_instance_valid(_sandbox):
		_sandbox.free()
	_sandbox = Node2D.new()
	_sandbox.name = "CombatV511QASandbox"
	host.add_child(_sandbox)


func _wait_physics(n: int = 2) -> void:
	for _i in n:
		await host.get_tree().physics_frame


func _make_actor(
	actor_name: String,
	pos: Vector2,
	team_tag: String,
	max_hp: float = 100.0,
	max_poise: float = 30.0,
	defense: float = 0.0,
	atk_power: float = 0.0,
	hurtbox_layer: int = 64,
	shape_kind: String = "rect",
	shape_size: Vector2 = Vector2(14.0, 24.0)
) -> Dictionary:
	var root := Node2D.new()
	root.name = actor_name
	root.position = pos
	_sandbox.add_child(root)

	var cue := PFGameplayCueManager.new()
	cue.name = "Cue"
	root.add_child(cue)

	var asc := PFAbilitySystemComponent.new()
	asc.name = "ASC"
	asc.simulation_mode = PFAbilitySystemComponent.SimulationMode.MANUAL
	asc.rng_seed = 424242
	root.add_child(asc)
	asc.set_owner_actor(root)
	asc.set_cue_manager(cue)
	var defs: Array[PFAttributeDefinition] = PFStandardCombatLibrary.make_combat_actor_attributes(max_hp, 100.0, 50.0, 90.0, atk_power, defense, max_poise)
	asc.attributes.initialize_from_definitions(defs)
	asc.tags.add_tag_owned(team_tag, "qa_init", "initial", "qa_init")
	asc.tags.add_tag_owned("state.alive", "qa_init", "initial", "qa_init")

	var hb := PFHurtbox2D.new()
	hb.name = "Hurtbox"
	hb.hurtbox_id = "torso"
	hb.body_region = "body.torso"
	hb.hurtbox_priority = 10
	hb.collision_layer = hurtbox_layer
	hb.collision_mask = 0
	var cs := CollisionShape2D.new()
	match shape_kind:
		"circle":
			var c := CircleShape2D.new()
			c.radius = shape_size.x * 0.5
			cs.shape = c
		"capsule":
			var cap := CapsuleShape2D.new()
			cap.radius = shape_size.x * 0.5
			cap.height = maxf(shape_size.y, shape_size.x + 2.0)
			cs.shape = cap
		"segment":
			var sg := SegmentShape2D.new()
			sg.a = Vector2(0.0, -shape_size.y * 0.5)
			sg.b = Vector2(0.0, shape_size.y * 0.5)
			cs.shape = sg
		_:
			var r := RectangleShape2D.new()
			r.size = shape_size
			cs.shape = r
	hb.add_child(cs)
	root.add_child(hb)

	var combat := PFCombatComponent.new()
	combat.name = "Combat"
	combat.simulation_mode = PFCombatComponent.CombatSimulationMode.MANUAL
	root.add_child(combat)
	combat.set_ability_system(asc)
	combat.initialize_combat()
	combat.register_hurtbox(hb)
	return {"root": root, "asc": asc, "cue": cue, "hurtbox": hb, "combat": combat}


func _make_circle_hb(hb_id: String, local_off: Vector2, rad: float, win_id: String = "w", mask: int = 64) -> PFHitboxDefinition:
	var hb := PFHitboxDefinition.new()
	hb.hitbox_id = hb_id
	hb.activation_window_id = win_id
	hb.shape_type = PFHitboxDefinition.ShapeType.CIRCLE
	hb.attachment_mode = PFHitboxDefinition.AttachmentMode.ATTACHED_LOCAL
	hb.local_offset = local_off
	hb.radius_px = rad
	hb.collision_mask = mask
	hb.enable_swept_detection = false
	return hb


func _step_actors(actors: Array[Dictionary], dt: float, ticks: int = 1) -> void:
	for _t in ticks:
		for a in actors:
			var asc: PFAbilitySystemComponent = a["asc"]
			var cc: PFCombatComponent = a["combat"]
			if asc != null and is_instance_valid(asc):
				asc.step_gameplay_tick(dt)
			if cc != null and is_instance_valid(cc):
				cc.step_combat_tick(dt)


func run_all() -> void:
	await _qa_c16_broad_phase_and_sampling()
	await _qa_c17_relative_motion_moving_hurtboxes()
	await _qa_c18_attack_lifecycle_finalization()
	await _qa_c19_animation_event_windows()
	await _qa_c20_defense_timing_boundaries()
	await _qa_c21_ownership_reentrancy_reservations()
	await _qa_c22_damage_mathematics_and_transactions()
	await _qa_c23_combat_coordinator_determinism()
	await _qa_c24_combo_buffer_charge_projectiles_hitstop()
	await _qa_c25_multi_hz_and_10k_stress()
	await _qa_c26_coordinated_perf_and_studio_readiness()
	await _qa_c27_full_e2e_v511_scenario()
	await _qa_c28_world_vs_local_time_and_comparator()
	await _qa_c29_piecewise_roundtrip_and_rotating_hurtbox()
	await _qa_c30_geometry_accuracy_contract()
	await _qa_c31_dodge_timing_vs_end_of_tick_tag()
	await _qa_c32_real_hybrid_animation_event_integration()
	if _sandbox != null and is_instance_valid(_sandbox):
		_sandbox.free()
		_sandbox = null


# ============================================================================== C16: BROAD PHASE & SAMPLING (§§1-7, 68-69)
func _qa_c16_broad_phase_and_sampling() -> void:
	_reset_sandbox()
	# 1. Аналитический тест консервативного Broad Phase на 8 ориентациях (64 плотных точки дуги обязаны лежать строго внутри AABB!)
	var cases: Array[Array] = [
		[Vector2(0, 0), Vector2(40, -40), Vector2(0, 0), Vector2(40, 40)],     # -45..+45 (вершина дуги в +X!)
		[Vector2(0, 0), Vector2(20, -34.64), Vector2(0, 0), Vector2(20, 34.64)], # -60..+60 (4-pt AABB кончается на x=20, вершина на x=40!)
		[Vector2(0, 0), Vector2(-35, -20), Vector2(0, 0), Vector2(35, -20)],   # верхняя дуга (вершина в -Y!)
		[Vector2(0, 0), Vector2(-20, -35), Vector2(0, 0), Vector2(-20, 35)],   # левая дуга (вершина в -X!)
		[Vector2(-15, 0), Vector2(15, -30), Vector2(25, 10), Vector2(55, 40)], # перенос + поворот
		[Vector2(0, 0), Vector2(20, -15), Vector2(0, 0), Vector2(60, 25)],     # изменение длины L0->L1
		[Vector2(10, 10), Vector2(50, 10), Vector2(10, 10), Vector2(10, 50)],  # стационарная база, 90°
		[Vector2(0, 0), Vector2(30, 0), Vector2(30, 20), Vector2(30, 50)],     # движущаяся база + поворот
	]
	var all_contained: bool = true
	var rad: float = 4.0
	for c in cases:
		var a0: Vector2 = c[0]; var b0: Vector2 = c[1]; var a1: Vector2 = c[2]; var b1: Vector2 = c[3]
		var aabb: Rect2 = PFSweptHitbox2D.compute_broad_phase_aabb(a0, b0, a1, b1, rad)
		for k in 65:
			var t: float = float(k) / 64.0
			var seg: Dictionary = PFSweptHitbox2D.interpolate_weapon_segment(a0, b0, a1, b1, t)
			var pa: Vector2 = seg["start"] as Vector2
			var pb: Vector2 = seg["end"] as Vector2
			if not aabb.has_point(pa) or not aabb.has_point(pb):
				all_contained = false
				break
			# Проверяем также границу радиуса (с небольшим допуском 0.01)
			if not aabb.grow(0.02).has_point(pb + Vector2(rad, 0)) or not aabb.grow(0.02).has_point(pb - Vector2(rad, 0)):
				all_contained = false
				break
		if not all_contained:
			break

	# 2. Реальный физический тест БЕЗ decoy-объектов в сцене (§68)!
	#    Только ONE маленькая цель строго в вершине дуги (40, 0), далеко за 4-точечным AABB (x <= 20)!
	var atk := _make_actor("C16_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var apex_tgt := _make_actor("C16_Apex", Vector2(40, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "circle", Vector2(6.0, 6.0))
	await _wait_physics(2)
	var space: PhysicsDirectSpaceState2D = host.get_world_2d().direct_space_state
	var hb := PFHitboxDefinition.make_swept_weapon("c16_arc", "item_root", "item_tip", 4.0, "w")
	hb.collision_mask = 64
	hb.max_sweep_substeps = 24
	hb.max_geometric_error_px = 1.0
	var sw: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb,
		Vector2(0, 0), Vector2(20, -34.64),
		Vector2(0, 0), Vector2(20, 34.64),
		0.0, 1.0, atk["root"], atk["asc"], "w", "logical", false
	)
	var tr: Dictionary = sw["trace"] as Dictionary
	var apex_hit_ok: bool = (not bool(tr["broad_skipped"])) and (sw["candidates"] as Array).size() == 1 and ((sw["candidates"] as Array)[0] as PFHitCandidate).target_entity == apex_tgt["root"]

	# 3. Честная семантика интервалов семплирования и бюджета (§§4-7)
	var ok_plan: Dictionary = PFSweptHitbox2D.compute_adaptive_sweep_plan(
		Vector2(0, 0), Vector2(20, -34.64), Vector2(0, 0), Vector2(20, 34.64), 4.0, 1.0, 48, 300.0
	)
	var lim_plan: Dictionary = PFSweptHitbox2D.compute_adaptive_sweep_plan(
		Vector2(0, 0), Vector2(40, 0), Vector2(0, 0), Vector2(-40, 0), 3.0, 0.5, 4, 300.0
	)
	var nonlin_plan: Dictionary = PFSweptHitbox2D.compute_adaptive_sweep_plan(
		Vector2(0, 0), Vector2(40, 0), Vector2(0, 0), Vector2(-39.5, 4.0), 4.0, 1.0, 64, 300.0
	)
	var errs_ok: Dictionary = ok_plan["errors"] as Dictionary
	var sampling_ok: bool = (
		int(ok_plan["sample_count"]) == int(ok_plan["actual_intervals"]) + 1
		and bool(ok_plan["sampling_error_within_tolerance"])
		and (not bool(ok_plan["guaranteed_coverage"]))
		and float(ok_plan["guaranteed_error_bound_px"]) >= 0.0
		and String(ok_plan["accuracy"]) == "swept_adaptive"
		and int(lim_plan["actual_intervals"]) == 4
		and int(lim_plan["sample_count"]) == 5
		and int(lim_plan["requested_intervals"]) > 4
		and (not bool(lim_plan["sampling_error_within_tolerance"]))
		and (not bool(lim_plan["guaranteed_coverage"]))
		and String(lim_plan["accuracy"]) == "swept_budget_limited"
		and is_equal_approx(float(lim_plan["effective_radius"]), 3.0) # БЕЗ скрытого раздувания радиуса!
		and errs_ok.has("trajectory_reconstruction_error_px")
		and errs_ok.has("sampling_error_px")
		and errs_ok.has("shape_approximation_error_px")
		and errs_ok.has("target_motion_error_px")
		and errs_ok.has("contact_position_error_px")
		and String(nonlin_plan["accuracy"]) == "swept_nonlinear_approx"
		and (not bool(nonlin_plan["sampling_error_within_tolerance"]))
		and not bool(nonlin_plan["guaranteed_coverage"])
	)

	# 4. Piecewise intermediate poses (§7): дуга через (40, 0) задана тремя позами
	var pw_poses: Array[Dictionary] = [
		{"t": 0.0, "start": Vector2(0, 0), "end": Vector2(0, -40)},
		{"t": 0.5, "start": Vector2(0, 0), "end": Vector2(40, 0)},
		{"t": 1.0, "start": Vector2(0, 0), "end": Vector2(0, 40)},
	]
	var pw_sw: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb,
		Vector2(0, 0), Vector2(0, -40), Vector2(0, 0), Vector2(0, 40),
		0.0, 1.0, atk["root"], atk["asc"], "w", "logical", false, -1.0, "", "", -999999, -1.0,
		false, false, [], pw_poses
	)
	var pw_ok: bool = (pw_sw["candidates"] as Array).size() == 1

	_check(
		all_contained and apex_hit_ok and sampling_ok and pw_ok,
		"C16 (§§1-7 Broad Phase & Sampling): 8_orientations=%s apex_no_decoy=%s honest_sampling+5errors=%s piecewise=%s (req=%d act=%d samp=%d)" % [
			str(all_contained), str(apex_hit_ok), str(sampling_ok), str(pw_ok),
			int(lim_plan["requested_intervals"]), int(lim_plan["actual_intervals"]), int(lim_plan["sample_count"])
		]
	)


# ============================================================================== C17: RELATIVE MOTION & MOVING HURTBOXES (ALL 11 + 4 SHAPES, §§8-12, 70)
func _qa_c17_relative_motion_moving_hurtboxes() -> void:
	_reset_sandbox()
	var atk := _make_actor("C17_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var t_rect := _make_actor("C17_Rect", Vector2(0, -1000), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "rect", Vector2(10.0, 14.0))
	var t_circ := _make_actor("C17_Circ", Vector2(0, -1000), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "circle", Vector2(12.0, 12.0))
	var t_cap := _make_actor("C17_Cap", Vector2(0, -1000), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "capsule", Vector2(10.0, 22.0))
	var t_seg := _make_actor("C17_Seg", Vector2(0, -1000), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "segment", Vector2(4.0, 20.0))
	await _wait_physics(2)

	var space: PhysicsDirectSpaceState2D = host.get_world_2d().direct_space_state
	var hb := PFHitboxDefinition.make_swept_weapon("c17_sw", "item_root", "item_tip", 4.0, "w")
	hb.collision_mask = 64
	hb.max_sweep_substeps = 48
	hb.max_geometric_error_px = 1.0

	var run_rel := func(tgt: Dictionary, tgt_p0: Vector2, tgt_p1: Vector2, w_a0: Vector2, w_b0: Vector2, w_a1: Vector2, w_b1: Vector2, rot0: float = 0.0, rot1: float = 0.0, teleport_tgt: bool = false) -> Dictionary:
		var root: Node2D = tgt["root"]
		var hurt: PFHurtbox2D = tgt["hurtbox"]
		root.position = tgt_p0
		root.rotation = rot0
		var snap := PFHurtboxSnapshot.new()
		snap.capture_from_hurtbox(hurt, 1, false, "")
		if teleport_tgt:
			hurt.notify_discontinuity("teleport")
		root.position = tgt_p1
		root.rotation = rot1
		snap.capture_from_hurtbox(hurt, 2, false, "")
		var sw_out: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
			space, hb, w_a0, w_b0, w_a1, w_b1, 0.0, 1.0,
			atk["root"], atk["asc"], "w", "logical", false, -1.0, "", "", -999999, -1.0,
			false, false, [snap]
		)
		root.position = Vector2(0, -1000)
		root.rotation = 0.0
		return sw_out

	# 1. Стационарное оружие + быстрая цель пересекает его
	var s1: Dictionary = run_rel.call(t_rect, Vector2(-60, 0), Vector2(60, 0), Vector2(0, -10), Vector2(0, 10), Vector2(0, -10), Vector2(0, 10))
	var ok1: bool = (s1["candidates"] as Array).size() == 1 and absf(((s1["candidates"] as Array)[0] as PFHitCandidate).contact_time_01 - 0.5) < 0.15
	# 2. Движущееся оружие + стационарная цель
	var s2: Dictionary = run_rel.call(t_rect, Vector2(0, 0), Vector2(0, 0), Vector2(-50, -8), Vector2(-50, 8), Vector2(50, -8), Vector2(50, 8))
	var ok2: bool = (s2["candidates"] as Array).size() == 1
	# 3. Встречное движение (оружие вправо, цель влево) -> контакт ровно около t=0.5!
	var s3: Dictionary = run_rel.call(t_rect, Vector2(50, 0), Vector2(-50, 0), Vector2(-50, -8), Vector2(-50, 8), Vector2(50, -8), Vector2(50, 8))
	var ok3: bool = (s3["candidates"] as Array).size() == 1 and absf(((s3["candidates"] as Array)[0] as PFHitCandidate).contact_time_01 - 0.5) < 0.12
	# 4. Попутное движение (оружие быстрее цели и догоняет её в x=60)
	var s4: Dictionary = run_rel.call(t_rect, Vector2(20, 0), Vector2(60, 0), Vector2(-20, -8), Vector2(-20, 8), Vector2(80, -8), Vector2(80, 8))
	var ok4: bool = (s4["candidates"] as Array).size() == 1
	# 5. Цель пересекает траекторию и покидает зону ДО конца тика (в конце тика цель в x=100, оружие в x=0!) -> HIT!
	var s5: Dictionary = run_rel.call(t_rect, Vector2(-60, 0), Vector2(100, 0), Vector2(0, -10), Vector2(0, 10), Vector2(0, -10), Vector2(0, 10))
	var ok5: bool = (s5["candidates"] as Array).size() == 1
	# 6. Цель приходит в конечную точку ПОСЛЕ ухода оружия -> 0 ЛОЖНЫХ ПОПАДАНИЙ!
	#    t=0: weapon x=0, target x=-70; t=1: weapon x=90, target x=0 (weapon ушло раньше, пересечения никогда не было!)
	var s6: Dictionary = run_rel.call(t_rect, Vector2(-70, 0), Vector2(0, 0), Vector2(0, -8), Vector2(0, 8), Vector2(90, -8), Vector2(90, 8))
	var ok6: bool = (s6["candidates"] as Array).is_empty()
	# 7. Вращающийся Hurtbox (вытянутый прямоугольник 4x36 поворачивается на 90° и задевает точку (14, 0)!)
	var t_rot := _make_actor("C17_Rot", Vector2(0, -1000), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "rect", Vector2(4.0, 36.0))
	var s7: Dictionary = run_rel.call(t_rot, Vector2(0, 0), Vector2(0, 0), Vector2(14, 0), Vector2(14, 0), Vector2(14, 0), Vector2(14, 0), 0.0, PI * 0.5)
	var ok7: bool = (s7["candidates"] as Array).size() == 1
	# 8. Multi-hurtbox движущееся существо (Head prio=20 + Torso prio=10 движутся вместе -> побеждает Head!)
	var t_multi := _make_actor("C17_Multi", Vector2(0, -1000), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "rect", Vector2(12.0, 16.0))
	var head_hb := PFHurtbox2D.new()
	head_hb.name = "HeadHB"
	head_hb.hurtbox_id = "head"
	head_hb.body_region = "body.head"
	head_hb.hurtbox_priority = 25
	head_hb.collision_layer = 64
	var hcs := CollisionShape2D.new()
	var hcs_r := CircleShape2D.new()
	hcs_r.radius = 6.0
	hcs.shape = hcs_r
	head_hb.add_child(hcs)
	(t_multi["root"] as Node2D).add_child(head_hb)
	var m_snaps: Array = []
	for h_i in [t_multi["hurtbox"], head_hb]:
		var ms := PFHurtboxSnapshot.new()
		(t_multi["root"] as Node2D).position = Vector2(-40, 0)
		ms.capture_from_hurtbox(h_i, 1)
		(t_multi["root"] as Node2D).position = Vector2(40, 0)
		ms.capture_from_hurtbox(h_i, 2)
		m_snaps.append(ms)
	var s8: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb, Vector2(0, -10), Vector2(0, 10), Vector2(0, -10), Vector2(0, 10),
		0.0, 1.0, atk["root"], atk["asc"], "w", "logical", false, -1.0, "", "", -999999, -1.0,
		false, false, m_snaps
	)
	var s8_col: Array[PFHitCandidate] = PFHitResolver.collapse_multi_hurtbox_per_target(
		PFHitResolver.sort_candidates_deterministic(s8["candidates"] as Array[PFHitCandidate]), false
	)
	var ok8: bool = s8_col.size() == 1 and s8_col[0].hurtbox_id == "head"
	(t_multi["root"] as Node2D).position = Vector2(0, -1000)
	# 9. Телепортация цели через атаку (`notify_discontinuity`) -> 0 ЛОЖНЫХ ПОПАДАНИЙ!
	var s9: Dictionary = run_rel.call(t_rect, Vector2(-60, 0), Vector2(60, 0), Vector2(0, -10), Vector2(0, 10), Vector2(0, -10), Vector2(0, 10), 0.0, 0.0, true)
	var ok9: bool = (s9["candidates"] as Array).is_empty()
	# 10. Совместное движение на платформе (оружие и цель едут синхронно на дистанции 30px) -> 0 ЛОЖНЫХ ПОПАДАНИЙ!
	var s10: Dictionary = run_rel.call(t_rect, Vector2(30, 0), Vector2(110, 0), Vector2(0, -8), Vector2(0, 8), Vector2(80, -8), Vector2(80, 8))
	var ok10: bool = (s10["candidates"] as Array).is_empty()
	# 11. Одновременный рывок двух акторов навстречу
	var s11: Dictionary = run_rel.call(t_circ, Vector2(45, 0), Vector2(-35, 0), Vector2(-45, 0), Vector2(-35, 0), Vector2(35, 0), Vector2(45, 0))
	var ok11: bool = (s11["candidates"] as Array).size() == 1
	# 12. Все 4 формы Hurtbox в относительном движении: Circle, Capsule, Rectangle, Segment!
	var sh_cap: Dictionary = run_rel.call(t_cap, Vector2(-50, 0), Vector2(50, 0), Vector2(0, -5), Vector2(0, 5), Vector2(0, -5), Vector2(0, 5))
	var sh_seg: Dictionary = run_rel.call(t_seg, Vector2(-50, 0), Vector2(50, 0), Vector2(0, -5), Vector2(0, 5), Vector2(0, -5), Vector2(0, 5))
	var shapes4_ok: bool = ok1 and ok11 and (sh_cap["candidates"] as Array).size() == 1 and (sh_seg["candidates"] as Array).size() == 1

	_check(
		ok1 and ok2 and ok3 and ok4 and ok5 and ok6 and ok7 and ok8 and ok9 and ok10 and ok11 and shapes4_ok,
		"C17 (§§8-12 Relative Motion 11/11 + 4 Shapes): stat+fast=%s move+stat=%s headon=%s samedir=%s cross_leave=%s endpose_0FP=%s rot=%s multi=%s tele_0FP=%s plat_0FP=%s dash=%s 4shapes=%s" % [
			str(ok1), str(ok2), str(ok3), str(ok4), str(ok5), str(ok6), str(ok7), str(ok8), str(ok9), str(ok10), str(ok11), str(shapes4_ok)
		]
	)


# ============================================================================== C18: ATTACK LIFECYCLE FINALIZATION (§§13-15, 71)
func _qa_c18_attack_lifecycle_finalization() -> void:
	_reset_sandbox()
	var atk := _make_actor("C18_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var def := _make_actor("C18_Def", Vector2(18, 0), "team.enemy", 200.0, 30.0, 0.0, 0.0, 64)
	await _wait_physics(2)
	var a_cmb: PFCombatComponent = atk["combat"]
	var a_asc: PFAbilitySystemComponent = atk["asc"]
	var d_asc: PFAbilitySystemComponent = def["asc"]

	# 1. Финальный тик атаки (активное окно [0.06, 0.10], total=0.10 -> завершение и попадание в ОДНОМ финальном тике!)
	var fin_atk := PFAttackDefinition.new()
	fin_atk.attack_id = "c18_final_tick"
	fin_atk.startup_duration = 0.06
	fin_atk.active_duration = 0.04
	fin_atk.recovery_duration = 0.0
	var hb1 := _make_circle_hb("hb_fin", Vector2(18, 0), 12.0, "w_fin")
	hb1.collision_mask = 64
	fin_atk.hitboxes = [hb1]
	fin_atk.damage_profile = PFDamageProfile.make("dp_fin", 25.0, "damage.physical", 5.0, 5.0, 0.0)
	fin_atk.damage_profile.source_scaling_factor = 0.0
	fin_atk.damage_profile.armor_model = PFDamageProfile.ArmorModel.NONE
	fin_atk.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	fin_atk.attack_windows = [PFAttackWindow.make("w_fin", PFAttackWindow.WindowType.HITBOX, 0.06, 0.10, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["hb_fin"]))]
	a_cmb.register_attack(fin_atk, {})
	a_cmb.try_start_attack("c18_final_tick")
	_step_actors([atk, def], 0.05, 1) # t=0.05 (startup)
	_step_actors([atk, def], 0.05, 1) # t=0.10 (финальный тик! окно [0.06, 0.10] + COMPLETED)
	var final_tick_ok: bool = is_equal_approx(d_asc.get_attribute_value("health"), 175.0) and a_cmb.get_active_attacks().is_empty()

	# 2. Вся короткая атака (0.04s startup + 0.02s active + 0.03s recovery = 0.09s) за ОДИН тик 0.10s! (§15)
	var short_atk := PFAttackDefinition.new()
	short_atk.attack_id = "c18_single_tick"
	short_atk.startup_duration = 0.04
	short_atk.active_duration = 0.02
	short_atk.recovery_duration = 0.03
	var hb2 := _make_circle_hb("hb_sh", Vector2(18, 0), 12.0, "w_sh")
	hb2.collision_mask = 64
	short_atk.hitboxes = [hb2]
	short_atk.damage_profile = PFDamageProfile.make("dp_sh", 20.0, "damage.physical", 5.0, 5.0, 0.0)
	short_atk.damage_profile.source_scaling_factor = 0.0
	short_atk.damage_profile.armor_model = PFDamageProfile.ArmorModel.NONE
	short_atk.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	short_atk.attack_windows = [PFAttackWindow.make("w_sh", PFAttackWindow.WindowType.HITBOX, 0.04, 0.06, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["hb_sh"]))]
	a_cmb.register_attack(short_atk, {})
	var end_count := {"n": 0}
	var end_cb := func(_inst: PFAttackInstance, _r: String) -> void: end_count["n"] = int(end_count["n"]) + 1
	a_cmb.attack_ended.connect(end_cb)
	a_cmb.try_start_attack("c18_single_tick")
	_step_actors([atk, def], 0.10, 1)
	var lhr: PFHitResult = a_cmb.get_last_hit_result()
	var single_tick_ok: bool = (
		is_equal_approx(d_asc.get_attribute_value("health"), 155.0)
		and a_cmb.get_active_attacks().is_empty()
		and int(end_count["n"]) == 1
		and lhr != null and lhr.is_accepted_hit()
	)
	a_cmb.attack_ended.disconnect(end_cb)

	# 3. Multi-window внутри одного тика (ONCE_PER_ACTIVE_WINDOW: 2 окна -> 2 попадания!)
	var mw_atk := PFAttackDefinition.new()
	mw_atk.attack_id = "c18_multi_1tick"
	mw_atk.startup_duration = 0.01
	mw_atk.active_duration = 0.07
	mw_atk.recovery_duration = 0.01
	mw_atk.hit_repeat_policy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ACTIVE_WINDOW
	mw_atk.max_hits_per_target = 4
	var hb3 := _make_circle_hb("hb_mw", Vector2(18, 0), 12.0, "")
	hb3.collision_mask = 64
	mw_atk.hitboxes = [hb3]
	mw_atk.damage_profile = PFDamageProfile.make("dp_mw", 10.0, "damage.physical", 2.0, 2.0, 0.0)
	mw_atk.damage_profile.source_scaling_factor = 0.0
	mw_atk.damage_profile.armor_model = PFDamageProfile.ArmorModel.NONE
	mw_atk.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	mw_atk.attack_windows = [
		PFAttackWindow.make("mw_1", PFAttackWindow.WindowType.HITBOX, 0.01, 0.03, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["hb_mw"])),
		PFAttackWindow.make("mw_2", PFAttackWindow.WindowType.HITBOX, 0.05, 0.07, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["hb_mw"])),
	]
	a_cmb.register_attack(mw_atk, {})
	a_cmb.try_start_attack("c18_multi_1tick")
	_step_actors([atk, def], 0.10, 1)
	var multi_1tick_ok: bool = is_equal_approx(d_asc.get_attribute_value("health"), 135.0)

	# 4. Отмена атаки ВНУТРИ `event.combat.hit.detected` -> удар отклоняется (ATTACK_CANCELLED_BEFORE_CONTACT), 0 урона!
	var hp_before_cancel: float = d_asc.get_attribute_value("health")
	var cancel_cb := func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.combat.hit.detected":
			a_cmb.cancel_attack(0, "cancelled_inside_detected")
	a_asc.gameplay_event_received.connect(cancel_cb)
	a_cmb.try_start_attack("c18_single_tick")
	_step_actors([atk, def], 0.10, 1)
	a_asc.gameplay_event_received.disconnect(cancel_cb)
	var cancel_res: PFHitResult = a_cmb.get_last_hit_result()
	var cancel_in_detect_ok: bool = (
		is_equal_approx(d_asc.get_attribute_value("health"), hp_before_cancel)
		and cancel_res != null and cancel_res.rejection_code == "ATTACK_CANCELLED_BEFORE_CONTACT"
	)

	_check(
		final_tick_ok and single_tick_ok and multi_1tick_ok and cancel_in_detect_ok,
		"C18 (§§13-15 Attack Finalization): final_tick_hit=%s single_tick_0.09s=%s multi_win_1tick=%s(hp=%.1f) cancel_in_detected=%s" % [
			str(final_tick_ok), str(single_tick_ok), str(multi_1tick_ok), d_asc.get_attribute_value("health"), str(cancel_in_detect_ok)
		]
	)


# ============================================================================== C19: ANIMATION-EVENT-DRIVEN WINDOWS (§§16-20, 72)
func _qa_c19_animation_event_windows() -> void:
	_reset_sandbox()
	var atk := _make_actor("C19_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var t_a := _make_actor("C19_A_30", Vector2(30, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "circle", Vector2(8.0, 8.0))
	var t_gap := _make_actor("C19_Gap_50", Vector2(50, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "circle", Vector2(8.0, 8.0))
	var t_c := _make_actor("C19_C_70", Vector2(70, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "circle", Vector2(8.0, 8.0))
	await _wait_physics(2)

	var a_cmb: PFCombatComponent = atk["combat"]
	var a_root: Node2D = atk["root"]

	var ev_atk := PFAttackDefinition.new()
	ev_atk.attack_id = "c19_ev_atk"
	ev_atk.startup_duration = 0.05
	ev_atk.active_duration = 0.20
	ev_atk.recovery_duration = 0.15
	ev_atk.end_on_animation_complete = true
	ev_atk.hit_repeat_policy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ACTIVE_WINDOW
	ev_atk.max_hits_per_target = 4
	var hb := _make_circle_hb("hb_ev", Vector2.ZERO, 5.0, "w_ev")
	hb.enable_swept_detection = true
	hb.collision_mask = 64
	ev_atk.hitboxes = [hb]
	ev_atk.damage_profile = PFDamageProfile.make("dp_ev", 15.0, "damage.physical", 5.0, 5.0, 0.0)
	ev_atk.damage_profile.source_scaling_factor = 0.0
	ev_atk.damage_profile.armor_model = PFDamageProfile.ArmorModel.NONE
	ev_atk.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	var w_ev := PFAttackWindow.make("w_ev", PFAttackWindow.WindowType.HITBOX, 0.0, 0.5, PFAttackWindow.TimeSource.ANIMATION_EVENT_DRIVEN, PackedStringArray(["hb_ev"]))
	w_ev.open_event_name = "hb_open"
	w_ev.close_event_name = "hb_close"
	ev_atk.attack_windows = [w_ev]
	a_cmb.register_attack(ev_atk, {})

	# 1. Двойное Open/Close [0.20, 0.40] + [0.60, 0.80] внутри одного тика, пока атакующий едет x=0 -> x=100!
	#    Цель A (x=30 -> t=0.30) ПОПАДАЕТ, цель Gap (x=50 -> t=0.50) НЕ ПОПАДАЕТ, цель C (x=70 -> t=0.70) ПОПАДАЕТ!
	a_root.position = Vector2(0, 0)
	a_cmb.try_start_attack("c19_ev_atk")
	var inst1: PFAttackInstance = a_cmb.get_primary_active_attack()
	inst1.animation_playback_instance_id = 42
	inst1.has_registered_playback_instance = true

	# Проверяем строгий отсев чужого ID (999) и неизвестного ID (0)! (§19)
	a_cmb._on_animation_event("hb_open", 999, {"normalized_event_time": 0.1})
	a_cmb._on_animation_event("hb_open", 0, {"normalized_event_time": 0.1})
	var strict_id_ok: bool = (not inst1.is_window_open("w_ev")) and inst1.window_transitions.is_empty()

	# Теперь подаём два раздельных окна с правильным playback_instance_id = 42:
	a_cmb._on_animation_event("hb_open", 42, {"normalized_event_time": 0.20})
	a_cmb._on_animation_event("hb_close", 42, {"normalized_event_time": 0.40})
	a_cmb._on_animation_event("hb_open", 42, {"normalized_event_time": 0.60})
	a_cmb._on_animation_event("hb_close", 42, {"normalized_event_time": 0.80})
	a_root.position = Vector2(100, 0)
	_step_actors([atk, t_a, t_gap, t_c], 0.05, 1)

	var double_split_ok: bool = (
		is_equal_approx((t_a["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 85.0)
		and is_equal_approx((t_gap["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 100.0) # НЕТ слияния в [0.20, 0.80]!
		and is_equal_approx((t_c["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 85.0)
	)
	a_cmb.cancel_attack(0, "next_subtest")

	# 2. Animation Complete в середине активного event-driven окна (§20): попадание НЕ теряется, затем атака завершается!
	a_root.position = Vector2(30, 0)
	a_cmb.try_start_attack("c19_ev_atk")
	var inst2: PFAttackInstance = a_cmb.get_primary_active_attack()
	inst2.animation_playback_instance_id = 77
	inst2.has_registered_playback_instance = true
	a_cmb._on_animation_event("hb_open", 77, {"normalized_event_time": 0.25})
	# Анимация завершилась до тика (закрыла окно и поставила deferred completion!)
	a_cmb._on_animation_playback_ended("upper", "strike", 77)
	var deferred_alive_ok: bool = inst2.is_running() and inst2.pending_animation_complete
	_step_actors([atk, t_a], 0.05, 1)
	var anim_complete_hit_ok: bool = (
		deferred_alive_ok
		and is_equal_approx((t_a["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 70.0)
		and a_cmb.get_active_attacks().is_empty()
	)

	# 3. Event-time geometry pose (§18): окно открывается/закрывается с явной геометрией на (70, 0), даже если актор в (0, 0)!
	a_root.position = Vector2(0, 0)
	a_cmb.try_start_attack("c19_ev_atk")
	var inst3: PFAttackInstance = a_cmb.get_primary_active_attack()
	inst3.animation_playback_instance_id = 88
	inst3.has_registered_playback_instance = true
	a_cmb._on_animation_event("hb_open", 88, {
		"normalized_event_time": 0.20,
		"event_geometry_source": "event_time_geometry",
		"event_geometry_validity": true,
		"event_geometry_pose": {"start": Vector2(66, 0), "end": Vector2(68, 0)},
	})
	a_cmb._on_animation_event("hb_close", 88, {
		"normalized_event_time": 0.60,
		"event_geometry_source": "event_time_geometry",
		"event_geometry_validity": true,
		"event_geometry_pose": {"start": Vector2(72, 0), "end": Vector2(74, 0)},
	})
	_step_actors([atk, t_c], 0.05, 1)
	var ev_geom_ok: bool = is_equal_approx((t_c["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 70.0)
	a_cmb.cancel_attack(0, "cleanup")

	_check(
		strict_id_ok and double_split_ok and anim_complete_hit_ok and ev_geom_ok,
		"C19 (§§16-20 Event Windows): strict_playback_id=%s split_0.2_0.4_and_0.6_0.8_no_merge=%s deferred_anim_complete=%s event_geometry=%s(tc_hp=%.1f)" % [
			str(strict_id_ok), str(double_split_ok), str(anim_complete_hit_ok), str(ev_geom_ok), (t_c["asc"] as PFAbilitySystemComponent).get_attribute_value("health")
		]
	)


# ============================================================================== C20: DEFENSE TIMING & BOUNDARIES (§§21-24, 73)
func _qa_c20_defense_timing_boundaries() -> void:
	_reset_sandbox()
	var atk := _make_actor("C20_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var def := _make_actor("C20_Def", Vector2(20, 0), "team.enemy", 200.0, 30.0, 0.0, 0.0, 64)
	await _wait_physics(2)

	var d_cmb: PFCombatComponent = def["combat"]
	var d_asc: PFAbilitySystemComponent = def["asc"]
	var prof: PFDefenseProfile = d_cmb.defense_profile
	prof.parry_startup_sec = 0.002
	prof.parry_active_window_sec = 0.006 # [0.002, 0.008) внутри одного 16.67ms тика!
	prof.perfect_parry_window_sec = 0.004
	prof.parry_recovery_sec = 0.020
	prof.dodge_startup_sec = 0.002
	prof.dodge_iframe_duration_sec = 0.006 # [0.002, 0.008) внутри 16.67ms тика!
	prof.dodge_recovery_sec = 0.020

	var make_timed_req := func(ct: float, tick_start: float, tick_dur: float, can_dodge: bool = true) -> PFHitRequest:
		var dp := PFDamageProfile.make("c20_dp", 20.0, "damage.physical", 5.0, 5.0, 0.0)
		dp.source_scaling_factor = 0.0
		dp.armor_model = PFDamageProfile.ArmorModel.NONE
		dp.can_be_dodged = can_dodge
		var r := PFHitRequest.new()
		r.source_entity = atk["root"]
		r.source_asc = atk["asc"]
		r.source_combat = atk["combat"]
		r.target_entity = def["root"]
		r.target_entity_id = (def["root"] as Node).get_instance_id()
		r.target_asc = d_asc
		r.target_combat = d_cmb
		r.hurtbox = def["hurtbox"]
		r.damage_profile = dp
		r.tick_start_time = tick_start
		r.tick_duration = tick_dur
		r.estimated_contact_time = ct
		r.event_time = ct
		return r

	# 1. Короткое окно Parry [0.002, 0.008) внутри тика dt=0.01667! К концу тика parry уже в RECOVERY,
	#    но контакт в t=0.005 попадает в историю и даёт PARRIED!
	d_cmb.set_facing_direction(Vector2.LEFT)
	d_cmb.defense_controller.start_parry(Vector2.LEFT)
	d_cmb.step_combat_tick(0.01667)
	var parry_already_recovery: bool = d_cmb.defense_controller.parry_phase == PFDefenseController.ParryPhase.RECOVERY
	# Проверяем все 5 границ полуоткрытого интервала [0.002, 0.008):
	var r_before: PFHitResult = PFHitResolver.resolve_hit(make_timed_req.call(0.001, 0.0, 0.01667))
	var r_at_start: PFHitResult = PFHitResolver.resolve_hit(make_timed_req.call(0.002, 0.0, 0.01667))
	var r_inside: PFHitResult = PFHitResolver.resolve_hit(make_timed_req.call(0.005, 0.0, 0.01667))
	var r_at_end: PFHitResult = PFHitResolver.resolve_hit(make_timed_req.call(0.008, 0.0, 0.01667))
	var r_after: PFHitResult = PFHitResolver.resolve_hit(make_timed_req.call(0.010, 0.0, 0.01667))
	var half_open_ok: bool = (
		parry_already_recovery
		and (not r_before.parried)
		and r_at_start.parried
		and r_inside.parried
		and (not r_at_end.parried) # Полуоткрытый [start, end) -> на end уже не активно!
		and (not r_after.parried)
	)
	d_cmb.defense_controller.clear_all_defenses()
	d_cmb.reaction_controller.clear_active_reaction("reset")

	# 2. Короткое окно Dodge I-Frames [t0+0.002, t0+0.008) внутри 16.67ms тика!
	var t0_d: float = d_cmb.combat_time.get_gameplay_time()
	d_cmb.defense_controller.start_dodge(Vector2.RIGHT)
	d_cmb.step_combat_tick(0.01667)
	var r_d_hit: PFHitResult = PFHitResolver.resolve_hit(make_timed_req.call(t0_d + 0.005, t0_d, 0.01667, true))
	var r_d_end: PFHitResult = PFHitResolver.resolve_hit(make_timed_req.call(t0_d + 0.008, t0_d, 0.01667, true))
	var dodge_subtick_ok: bool = r_d_hit.dodged and (not r_d_end.dodged)
	d_cmb.defense_controller.clear_all_defenses()

	# 3. can_be_dodged = false пробивает Dodge I-Frames, НО уважает внешнюю state.invulnerable (§24)!
	prof.dodge_startup_sec = 0.0
	prof.dodge_iframe_duration_sec = 0.20
	d_cmb.defense_controller.start_dodge(Vector2.RIGHT)
	var r_undodge_pierce: PFHitResult = PFHitResolver.resolve_hit(make_timed_req.call(0.0, 0.0, 0.0, false))
	var ext_h: int = d_asc.tags.add_tag_owned("state.invulnerable", "shrine_blessing", "buff", "shrine_inv")
	var r_undodge_ext_inv: PFHitResult = PFHitResolver.resolve_hit(make_timed_req.call(0.0, 0.0, 0.0, false))
	d_asc.tags.remove_tag_handle(ext_h)
	d_cmb.defense_controller.clear_all_defenses()
	var undodge_vs_inv_ok: bool = (
		r_undodge_pierce.is_accepted_hit() and (not r_undodge_pierce.dodged) and (not r_undodge_pierce.immune)
		and r_undodge_ext_inv.outcome == PFHitResult.HitOutcome.IMMUNE and r_undodge_ext_inv.immune
	)

	_check(
		half_open_ok and dodge_subtick_ok and undodge_vs_inv_ok,
		"C20 (§§21-24 Defense Timing): parry_half_open_[2ms,8ms)=%s dodge_subtick=%s undodgeable_vs_external_inv=%s" % [
			str(half_open_ok), str(dodge_subtick_ok), str(undodge_vs_inv_ok)
		]
	)


# ============================================================================== C21: OWNERSHIP, REENTRANCY & RESERVATIONS (§§25-29, 37-41, 74)
func _qa_c21_ownership_reentrancy_reservations() -> void:
	_reset_sandbox()
	var atk := _make_actor("C21_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var def := _make_actor("C21_Def", Vector2(20, 0), "team.enemy", 200.0, 30.0, 0.0, 0.0, 64)
	await _wait_physics(2)

	var a_cmb: PFCombatComponent = atk["combat"]
	var a_asc: PFAbilitySystemComponent = atk["asc"]
	var d_asc: PFAbilitySystemComponent = def["asc"]

	# 1. Реентрантная отмена атаки внутри `tag_added` при open_attack_window -> 0 зависших тегов! (§25)
	var w_atk := PFAttackDefinition.new()
	w_atk.attack_id = "c21_tag_cancel"
	w_atk.startup_duration = 0.02
	w_atk.active_duration = 0.10
	w_atk.recovery_duration = 0.05
	var w_arm := PFAttackWindow.make("w_arm", PFAttackWindow.WindowType.ARMOR, 0.02, 0.12, PFAttackWindow.TimeSource.TIME_DRIVEN)
	w_arm.granted_tags = PackedStringArray(["state.super_armor", "state.custom_win_tag"])
	w_atk.attack_windows = [w_arm]
	a_cmb.register_attack(w_atk, {})
	var tag_cancel_cb := func(tag_str: String, _cnt: int, _src: String) -> void:
		if tag_str == "state.super_armor":
			a_cmb.cancel_attack(0, "cancelled_in_tag_added")
	a_asc.tags.tag_added.connect(tag_cancel_cb)
	a_cmb.try_start_attack("c21_tag_cancel")
	_step_actors([atk], 0.03, 1)
	a_asc.tags.tag_added.disconnect(tag_cancel_cb)
	var tag_reentrancy_ok: bool = (
		a_cmb.get_active_attacks().is_empty()
		and not a_asc.has_tag("state.super_armor")
		and not a_asc.has_tag("state.custom_win_tag")
	)

	# 2. Реентрантная отмена внутри `event.combat.attack.started` -> 0 осиротевших Attack Instance! (§26)
	var start_cancel_cb := func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.combat.attack.started":
			a_asc.cancel_abilities_with_tags(PackedStringArray(["ability.attack"]), "cancelled_in_started")
	a_asc.gameplay_event_received.connect(start_cancel_cb)
	a_cmb.try_start_attack("c21_tag_cancel")
	a_asc.gameplay_event_received.disconnect(start_cancel_cb)
	var start_reentrancy_ok: bool = a_cmb.get_active_attacks().is_empty() and a_asc.get_active_ability_instances().is_empty()

	# 3. Перекрывающиеся окна A и B для одного Hitbox (ref-counting! §28)
	var ov_atk := PFAttackDefinition.new()
	ov_atk.attack_id = "c21_overlap"
	ov_atk.startup_duration = 0.0
	ov_atk.active_duration = 0.20
	ov_atk.recovery_duration = 0.05
	var ov_hb := _make_circle_hb("shared_hb", Vector2(20, 0), 10.0, "")
	ov_hb.collision_mask = 64
	ov_atk.hitboxes = [ov_hb]
	ov_atk.attack_windows = [
		PFAttackWindow.make("win_a", PFAttackWindow.WindowType.HITBOX, 0.0, 0.10, PFAttackWindow.TimeSource.ANIMATION_EVENT_DRIVEN, PackedStringArray(["shared_hb"])),
		PFAttackWindow.make("win_b", PFAttackWindow.WindowType.HITBOX, 0.05, 0.15, PFAttackWindow.TimeSource.ANIMATION_EVENT_DRIVEN, PackedStringArray(["shared_hb"])),
	]
	a_cmb.register_attack(ov_atk, {})
	a_cmb.try_start_attack("c21_overlap")
	var ov_inst: PFAttackInstance = a_cmb.get_primary_active_attack()
	a_cmb.open_attack_window(ov_inst.attack_instance_id, "win_a", false)
	a_cmb.open_attack_window(ov_inst.attack_instance_id, "win_b", false)
	a_cmb.close_attack_window(ov_inst.attack_instance_id, "win_a")
	var still_active_after_a: bool = ov_inst.is_hitbox_active("shared_hb")
	a_cmb.close_attack_window(ov_inst.attack_instance_id, "win_b")
	var closed_after_b: bool = not ov_inst.is_hitbox_active("shared_hb")
	a_cmb.cancel_attack(0, "cleanup_ov")
	var overlap_hb_ok: bool = still_active_after_a and closed_after_b

	# 4. Hit Registry Reservation блокирует реентрантный второй PFHitRequest в `hit.detected` (§38)!
	var shared_reg := PFHitRegistry.new()
	shared_reg.repeat_policy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK
	shared_reg.max_hits_per_target = 1
	var dp := PFDamageProfile.make("c21_dp", 20.0, "damage.physical", 5.0, 5.0, 0.0)
	dp.source_scaling_factor = 0.0
	dp.armor_model = PFDamageProfile.ArmorModel.NONE
	dp.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	var nested_res_box := {"res": null, "triggered": false}
	var make_reg_req := func() -> PFHitRequest:
		var r := PFHitRequest.new()
		r.source_entity = atk["root"]
		r.source_asc = a_asc
		r.target_entity = def["root"]
		r.target_entity_id = (def["root"] as Node).get_instance_id()
		r.target_asc = d_asc
		r.target_combat = def["combat"]
		r.hurtbox = def["hurtbox"]
		r.damage_profile = dp
		r.hit_registry = shared_reg
		return r
	var reent_hit_cb := func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.combat.hit.detected" and not bool(nested_res_box["triggered"]):
			nested_res_box["triggered"] = true
			nested_res_box["res"] = PFHitResolver.resolve_hit(make_reg_req.call())
	a_asc.gameplay_event_received.connect(reent_hit_cb)
	var r_outer: PFHitResult = PFHitResolver.resolve_hit(make_reg_req.call())
	a_asc.gameplay_event_received.disconnect(reent_hit_cb)
	var r_inner: PFHitResult = nested_res_box["res"] as PFHitResult
	var reservation_ok: bool = (
		r_outer.is_accepted_hit()
		and r_inner != null and r_inner.outcome == PFHitResult.HitOutcome.ALREADY_HIT
		and r_inner.rejection_code == "DUPLICATE_HIT_RESERVATION"
		and shared_reg.get_active_reservation_count() == 0
		and is_equal_approx(d_asc.get_attribute_value("health"), 180.0)
	)

	# 5. Stale Hit Request replay ПОСЛЕ >600 других ударов (вытеснение глобального кольца 512! §37)
	var old_req: PFHitRequest = make_reg_req.call()
	old_req.hit_registry = null
	var r_old1: PFHitResult = PFHitResolver.resolve_hit(old_req)
	for _k in 560:
		PFHitResolver._mark_hit_id_processed(PFHitResolver.allocate_hit_id())
	var r_old_replay: PFHitResult = PFHitResolver.resolve_hit(old_req)
	var stale_replay_ok: bool = r_old1.is_accepted_hit() and r_old_replay.outcome == PFHitResult.HitOutcome.REJECTED and r_old_replay.rejection_code == "DUPLICATE_HIT_REQUEST"

	# 6. Составные Owner Tokens: отмена Attack #1 НЕ сбрасывает Reaction #1 (§27)!
	var ma: PFCombatMovementAdapter = a_cmb.movement_adapter
	ma.clear_all()
	var tok_atk: String = PFCombatMovementAdapter.make_owner_token("attack", 1, 100, 1)
	var tok_react: String = PFCombatMovementAdapter.make_owner_token("reaction", 1, 100, 2)
	ma.issue_command(PFCombatMovementAdapter.CommandKind.MOVEMENT_LOCK, tok_atk, Vector2.ZERO, 1.0, 20)
	ma.request_knockback(tok_react, Vector2(-120, 0), 0.5, 100.0, 0.0, 60)
	ma.cancel_for_owner(tok_atk)
	var comp_tokens_ok: bool = (not ma.is_movement_locked()) and ma.get_active_velocity().length() > 10.0
	ma.clear_all()

	_check(
		tag_reentrancy_ok and start_reentrancy_ok and overlap_hb_ok and reservation_ok and stale_replay_ok and comp_tokens_ok,
		"C21 (§§25-29,37-41 Ownership/Reentrancy): tag_cancel=%s start_cancel=%s overlap_hb=%s reservation=%s replay_gt512=%s comp_tokens=%s" % [
			str(tag_reentrancy_ok), str(start_reentrancy_ok), str(overlap_hb_ok),
			str(reservation_ok), str(stale_replay_ok), str(comp_tokens_ok)
		]
	)


# ============================================================================== C22: DAMAGE MATHEMATICS & TRANSACTIONS (§§42-49, 75)
func _qa_c22_damage_mathematics_and_transactions() -> void:
	_reset_sandbox()
	var atk := _make_actor("C22_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var def := _make_actor("C22_Def", Vector2(20, 0), "team.enemy", 200.0, 30.0, 0.0, 0.0, 64)
	await _wait_physics(2)
	var a_asc: PFAbilitySystemComponent = atk["asc"]
	var d_asc: PFAbilitySystemComponent = def["asc"]
	var d_cmb: PFCombatComponent = def["combat"]
	var d_hb: PFHurtbox2D = def["hurtbox"]

	var make_req := func(dp: PFDamageProfile) -> PFHitRequest:
		var r := PFHitRequest.new()
		r.source_entity = atk["root"]
		r.source_asc = a_asc
		r.source_combat = atk["combat"]
		r.target_entity = def["root"]
		r.target_entity_id = (def["root"] as Node).get_instance_id()
		r.target_asc = d_asc
		r.target_combat = d_cmb
		r.hurtbox = d_hb
		r.damage_profile = dp
		return r

	# 1. Shield Absorption с множителями 0.5, 1.0, 2.0 (§45)
	var shield_math_ok: bool = true
	for cfg in [
		{"mul": 2.0, "exp_sh_dmg": 20.0, "exp_sh_abs": 10.0, "exp_hp_dmg": 90.0, "exp_tot": 100.0, "exp_comb": 110.0},
		{"mul": 1.0, "exp_sh_dmg": 20.0, "exp_sh_abs": 20.0, "exp_hp_dmg": 80.0, "exp_tot": 100.0, "exp_comb": 100.0},
		{"mul": 0.5, "exp_sh_dmg": 20.0, "exp_sh_abs": 40.0, "exp_hp_dmg": 60.0, "exp_tot": 100.0, "exp_comb": 80.0},
	]:
		d_asc.set_attribute_base_value("health", 200.0, "reset")
		d_asc.set_attribute_base_value("shield", 20.0, "reset")
		var dp_s := PFDamageProfile.make("c22_sh", 100.0, "damage.physical", 0.0, 0.0, 0.0)
		dp_s.source_scaling_factor = 0.0
		dp_s.armor_model = PFDamageProfile.ArmorModel.NONE
		dp_s.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
		dp_s.shield_damage_multiplier = float(cfg["mul"])
		var rs: PFHitResult = PFHitResolver.resolve_hit(make_req.call(dp_s))
		if not (
			is_equal_approx(rs.actual_shield_damage, float(cfg["exp_sh_dmg"]))
			and is_equal_approx(rs.shield_absorbed, float(cfg["exp_sh_abs"]))
			and is_equal_approx(rs.actual_health_damage, float(cfg["exp_hp_dmg"]))
			and is_equal_approx(rs.actual_total_damage, float(cfg["exp_tot"]))
			and is_equal_approx(rs.combined_resource_damage, float(cfg["exp_comb"]))
		):
			shield_math_ok = false
	d_asc.set_attribute_base_value("shield", 0.0, "reset")

	# 2. Full Block (reduction=1.0) + min_damage=5.0 -> СТРОГО 0 урона (нет фантомного min_damage! §47)
	d_asc.set_attribute_base_value("health", 200.0, "reset")
	d_asc.set_attribute_base_value("stamina", 100.0, "reset")
	d_cmb.defense_profile.block_damage_reduction = 1.0
	d_cmb.set_facing_direction(Vector2.LEFT)
	d_cmb.defense_controller.start_block(Vector2.LEFT)
	var dp_fb := PFDamageProfile.make("c22_fb", 30.0, "damage.physical", 0.0, 10.0, 0.0)
	dp_fb.source_scaling_factor = 0.0
	dp_fb.armor_model = PFDamageProfile.ArmorModel.NONE
	dp_fb.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	dp_fb.min_damage = 5.0
	var r_fb: PFHitResult = PFHitResolver.resolve_hit(make_req.call(dp_fb))
	var full_block_zero_ok: bool = r_fb.blocked and is_equal_approx(r_fb.actual_total_damage, 0.0) and is_equal_approx(d_asc.get_attribute_value("health"), 200.0)

	# 3. Chip Damage (reduction=0.80) отправляет И `damage.dealt`, И `damage.received` (§48)!
	d_cmb.defense_profile.block_damage_reduction = 0.80
	var chip_ev := {"dealt": 0, "received": 0}
	var cb_d := func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.combat.damage.dealt": chip_ev["dealt"] = int(chip_ev["dealt"]) + 1
	var cb_r := func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.combat.damage.received": chip_ev["received"] = int(chip_ev["received"]) + 1
	a_asc.gameplay_event_received.connect(cb_d)
	d_asc.gameplay_event_received.connect(cb_r)
	var r_chip: PFHitResult = PFHitResolver.resolve_hit(make_req.call(dp_fb))
	a_asc.gameplay_event_received.disconnect(cb_d)
	d_asc.gameplay_event_received.disconnect(cb_r)
	var chip_events_ok: bool = r_chip.blocked and is_equal_approx(r_chip.actual_total_damage, 6.0) and int(chip_ev["dealt"]) == 1 and int(chip_ev["received"]) == 1
	d_cmb.defense_controller.stop_block()

	# 4. Multi-component Hurtbox Immunity: Physical 30 + Fire 15 при иммунитете Hurtbox к Physical -> Fire 15 проходит (§46)!
	d_asc.set_attribute_base_value("health", 200.0, "reset")
	d_hb.immune_damage_types = PackedStringArray(["damage.physical"])
	var dp_mc := PFDamageProfile.make("c22_mc", 30.0, "damage.physical", 0.0, 0.0, 0.0)
	dp_mc.source_scaling_factor = 0.0
	dp_mc.armor_model = PFDamageProfile.ArmorModel.NONE
	dp_mc.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	dp_mc.extra_damage_components = [{"damage_type": "damage.fire", "base_damage": 15.0, "source_scaling_factor": 0.0, "use_armor": false}]
	var r_mc: PFHitResult = PFHitResolver.resolve_hit(make_req.call(dp_mc))
	var multi_imm_ok: bool = r_mc.is_accepted_hit() and is_equal_approx(r_mc.actual_total_damage, 15.0) and is_equal_approx(d_asc.get_attribute_value("health"), 185.0)
	d_hb.immune_damage_types = PackedStringArray()

	# 5. Custom Calculator FORMULA_ONLY: НЕ обходит Dodge/Immunity и отсеивает NaN/Inf (§42)!
	var dp_cust := PFDamageProfile.make("c22_cust", 40.0, "damage.physical", 0.0, 0.0, 0.0)
	dp_cust.custom_calculator_mode = PFDamageProfile.CustomCalculatorMode.FORMULA_ONLY
	dp_cust.custom_calculator = func(_p, _req, _sa, _ta, _rng) -> Dictionary: return {"requested_damage": 40.0, "calculated_damage": 40.0}
	d_cmb.defense_profile.dodge_startup_sec = 0.0
	d_cmb.defense_profile.dodge_iframe_duration_sec = 0.2
	d_cmb.defense_controller.start_dodge(Vector2.RIGHT)
	var r_cust_dodge: PFHitResult = PFHitResolver.resolve_hit(make_req.call(dp_cust))
	d_cmb.defense_controller.clear_all_defenses()
	var dp_nan := PFDamageProfile.make("c22_nan", 40.0, "damage.physical", 0.0, 0.0, 0.0)
	dp_nan.custom_calculator = func(_p, _req, _sa, _ta, _rng) -> Dictionary: return {"requested_damage": NAN, "calculated_damage": INF}
	var hp_pre_nan: float = d_asc.get_attribute_value("health")
	var r_nan: PFHitResult = PFHitResolver.resolve_hit(make_req.call(dp_nan))
	var custom_guard_ok: bool = (
		r_cust_dodge.dodged and is_equal_approx(r_cust_dodge.actual_total_damage, 0.0)
		and r_nan.rejection_code == "INVALID_CUSTOM_DAMAGE"
		and is_equal_approx(d_asc.get_attribute_value("health"), hp_pre_nan)
	)

	# 6. Смерть от On-Hit Effect: прямой удар оставляет 10 HP, on_hit_effect добивает 25 HP -> killed_target + killed_by_on_hit_effect + 1 kill event (§49)!
	d_asc.set_attribute_base_value("health", 30.0, "reset")
	var dp_oh := PFDamageProfile.make("c22_onhit_kill", 20.0, "damage.physical", 0.0, 0.0, 0.0)
	dp_oh.source_scaling_factor = 0.0
	dp_oh.armor_model = PFDamageProfile.ArmorModel.NONE
	dp_oh.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	var lethal_eff := PFGameplayEffect.new()
	lethal_eff.effect_id = "ge_bonus_burst"
	lethal_eff.duration_policy = PFGameplayEffect.DurationPolicy.INSTANT
	lethal_eff.modifiers.append(PFAttributeModifier.make("health", PFAttributeModifier.Operation.ADD, -25.0))
	dp_oh.on_hit_effects = [lethal_eff]
	var kill_cnt := {"n": 0}
	var kill_cb := func(ev: PFGameplayEvent) -> void:
		if ev.event_tag == "event.combat.kill": kill_cnt["n"] = int(kill_cnt["n"]) + 1
	a_asc.gameplay_event_received.connect(kill_cb)
	var r_oh: PFHitResult = PFHitResolver.resolve_hit(make_req.call(dp_oh))
	a_asc.gameplay_event_received.disconnect(kill_cb)
	var onhit_death_ok: bool = (
		r_oh.killed_target and r_oh.killed_by_on_hit_effect
		and d_asc.has_tag("state.dead")
		and int(kill_cnt["n"]) == 1
	)

	_check(
		shield_math_ok and full_block_zero_ok and chip_events_ok and multi_imm_ok and custom_guard_ok and onhit_death_ok,
		"C22 (§§42-49 Damage Math): shield_0.5_1_2=%s fullblk_0min=%s chip_ev=%s multi_imm=%s custom_guard=%s onhit_kill=%s" % [
			str(shield_math_ok), str(full_block_zero_ok), str(chip_events_ok),
			str(multi_imm_ok), str(custom_guard_ok), str(onhit_death_ok)
		]
	)


# ============================================================================== C23: COMBAT COORDINATOR & SCENE TREE INDEPENDENCE (§§30-35, 76)
func _qa_c23_combat_coordinator_determinism() -> void:
	var run_duel := func(a_first_in_tree: bool, a_prio: int, b_prio: int, a_start: float, b_start: float) -> Dictionary:
		_reset_sandbox()
		var coord := PFCombatCoordinator2D.new()
		coord.simulation_mode = PFCombatCoordinator2D.CoordinatorSimulationMode.MANUAL
		_sandbox.add_child(coord)

		var actor_a: Dictionary
		var actor_b: Dictionary
		if a_first_in_tree:
			actor_a = _make_actor("Duelist_A", Vector2(0, 0), "team.player", 20.0, 30.0, 0.0, 0.0, 64)
			actor_b = _make_actor("Duelist_B", Vector2(18, 0), "team.enemy", 20.0, 30.0, 0.0, 0.0, 64)
		else:
			actor_b = _make_actor("Duelist_B", Vector2(18, 0), "team.enemy", 20.0, 30.0, 0.0, 0.0, 64)
			actor_a = _make_actor("Duelist_A", Vector2(0, 0), "team.player", 20.0, 30.0, 0.0, 0.0, 64)
		await _wait_physics(2)

		var ca: PFCombatComponent = actor_a["combat"]
		var cb: PFCombatComponent = actor_b["combat"]
		ca.set_facing_direction(Vector2.RIGHT)
		cb.set_facing_direction(Vector2.LEFT)
		coord.register_combat_component(ca)
		coord.register_combat_component(cb)
		coord.snapshot_initial_poses()

		var mk_atk := func(id: String, prio: int, w_s: float) -> PFAttackDefinition:
			var a := PFAttackDefinition.new()
			a.attack_id = id
			a.priority = prio
			a.startup_duration = w_s
			a.active_duration = 0.04
			a.recovery_duration = 0.02
			var hb := _make_circle_hb("hb_" + id, Vector2(18, 0), 12.0, "w")
			hb.collision_mask = 64
			a.hitboxes = [hb]
			a.damage_profile = PFDamageProfile.make("dp_" + id, 25.0, "damage.physical", 10.0, 10.0, 0.0)
			a.damage_profile.source_scaling_factor = 0.0
			a.damage_profile.armor_model = PFDamageProfile.ArmorModel.NONE
			a.attack_windows = [PFAttackWindow.make("w", PFAttackWindow.WindowType.HITBOX, w_s, w_s + 0.04, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["hb_" + id]))]
			return a

		ca.register_attack(mk_atk.call("a_strike", a_prio, a_start), {})
		cb.register_attack(mk_atk.call("b_strike", b_prio, b_start), {})
		ca.try_start_attack("a_strike")
		cb.try_start_attack("b_strike")
		coord.step_coordinated_tick(0.05)

		return {
			"hp_a": (actor_a["asc"] as PFAbilitySystemComponent).get_attribute_value("health"),
			"hp_b": (actor_b["asc"] as PFAbilitySystemComponent).get_attribute_value("health"),
			"a_dead": (actor_a["asc"] as PFAbilitySystemComponent).has_tag("state.dead"),
			"b_dead": (actor_b["asc"] as PFAbilitySystemComponent).has_tag("state.dead"),
		}

	# 1. Одновременный контакт (start=0.01 у обоих), но A имеет более высокий attack_priority (20 > 10) -> A убивает B, удар B подавляется!
	var r1_ab: Dictionary = await run_duel.call(true, 20, 10, 0.01, 0.01)
	var r1_ba: Dictionary = await run_duel.call(false, 20, 10, 0.01, 0.01)
	var prio_indep_ok: bool = (r1_ab == r1_ba) and (not bool(r1_ab["a_dead"])) and bool(r1_ab["b_dead"])

	# 2. B бьёт раньше внутри того же тика (0.005s vs 0.030s), даже при более низком приоритете -> B побеждает в ОБОИХ порядках Scene Tree!
	var r2_ab: Dictionary = await run_duel.call(true, 20, 10, 0.03, 0.005)
	var r2_ba: Dictionary = await run_duel.call(false, 20, 10, 0.03, 0.005)
	var time_indep_ok: bool = (r2_ab == r2_ba) and bool(r2_ab["a_dead"]) and (not bool(r2_ab["b_dead"]))

	_check(
		prio_indep_ok and time_indep_ok,
		"C23 (§§30-35 PFCombatCoordinator2D): priority_tree_order_independent=%s contact_time_tree_order_independent=%s" % [
			str(prio_indep_ok), str(time_indep_ok)
		]
	)


# ============================================================================== C24: COMBO, BUFFER, CHARGE, PROJECTILES & HIT STOP (§§50-57, 77)
func _qa_c24_combo_buffer_charge_projectiles_hitstop() -> void:
	_reset_sandbox()
	var atk := _make_actor("C24_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var def := _make_actor("C24_Def", Vector2(66, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "rect", Vector2(10.0, 24.0))
	var wall := StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	wall.position = Vector2(58, 0) # Тонкая стена (x=56..60) прямо перед целью на x=66!
	var wcs := CollisionShape2D.new()
	var wrs := RectangleShape2D.new()
	wrs.size = Vector2(4.0, 60.0)
	wcs.shape = wrs
	wall.add_child(wcs)
	_sandbox.add_child(wall)
	await _wait_physics(2)

	var a_cmb: PFCombatComponent = atk["combat"]
	var a_asc: PFAbilitySystemComponent = atk["asc"]

	# 1. Безопасная замена действия (§50): уклонение требует 40 Stamina, а у актора только 10 Stamina ->
	#    активная атака в Cancel Window НЕ отменяется при неудачном Dodge!
	var dodge_ab := PFGameplayAbility.new()
	dodge_ab.ability_id = "combat_dodge"
	dodge_ab.ability_tags = PackedStringArray(["ability.dodge"])
	dodge_ab.costs = {"stamina": 40.0}
	a_asc.grant_ability(dodge_ab, 1, "c24")

	var base_atk := PFAttackDefinition.new()
	base_atk.attack_id = "c24_base"
	base_atk.startup_duration = 0.05
	base_atk.active_duration = 0.15
	base_atk.recovery_duration = 0.10
	var cwin := PFAttackWindow.make("can_dodge", PFAttackWindow.WindowType.CANCEL, 0.0, 0.30, PFAttackWindow.TimeSource.TIME_DRIVEN)
	cwin.allowed_cancel_tags = PackedStringArray(["ability.dodge"])
	base_atk.attack_windows = [cwin]
	a_cmb.register_attack(base_atk, {"stamina": 0.0})

	a_asc.set_attribute_base_value("stamina", 10.0, "low_stam")
	a_cmb.try_start_attack("c24_base")
	_step_actors([atk], 0.02, 1)
	var atk_id_before: int = a_cmb.get_primary_active_attack().attack_instance_id
	a_cmb.submit_action("defense.dodge")
	var safe_replace_ok: bool = (
		a_cmb.get_primary_active_attack() != null
		and a_cmb.get_primary_active_attack().attack_instance_id == atk_id_before
	)
	a_cmb.clear_input_buffer()
	a_cmb.cancel_attack(0, "next")

	# 2. Реентрантный Input Buffer (§51): повторный вызов `_process_buffered_inputs()` внутри `attack_started` НЕ запускает команду дважды!
	var reent_starts := {"n": 0}
	var buf_reent_cb := func(_inst: PFAttackInstance) -> void:
		reent_starts["n"] = int(reent_starts["n"]) + 1
		if int(reent_starts["n"]) == 1:
			a_cmb._process_buffered_inputs()
	a_cmb.attack_started.connect(buf_reent_cb)
	a_cmb.submit_action("c24_base")
	a_cmb.attack_started.disconnect(buf_reent_cb)
	var reent_buf_ok: bool = int(reent_starts["n"]) == 1 and a_cmb.input_buffer.get_pending_count() == 0
	a_cmb.cancel_attack(0, "next")

	# 3. Авто-выпуск заряжаемой атаки использует ТОЧНЫЙ остаток времени тика (§53)!
	var ch_atk := PFAttackDefinition.new()
	ch_atk.attack_id = "c24_charge"
	ch_atk.is_chargeable = true
	ch_atk.min_charge_sec = 0.02
	ch_atk.max_charge_sec = 0.05
	ch_atk.startup_duration = 0.10
	ch_atk.active_duration = 0.10
	ch_atk.recovery_duration = 0.10
	a_cmb.register_attack(ch_atk, {})
	a_cmb.try_start_attack("c24_charge")
	_step_actors([atk], 0.08, 1) # 0.05s на заряд + строго 0.03s остатка на Startup (НЕ 0.08s!)
	var ch_inst: PFAttackInstance = a_cmb.get_primary_active_attack()
	var charge_rem_ok: bool = ch_inst != null and ch_inst.current_phase == PFAttackInstance.Phase.STARTUP and absf(ch_inst.elapsed_time - 0.03) < 0.002
	a_cmb.cancel_attack(0, "next")

	# 4. Быстрый снаряд: стена (x=58) ДО цели прямо за стеной (x=66) -> 0 урона сквозь стену (§54)!
	var dp_p := PFDamageProfile.make("c24_p", 30.0, "damage.arcane", 5.0, 5.0, 0.0)
	dp_p.source_scaling_factor = 0.0
	dp_p.armor_model = PFDamageProfile.ArmorModel.NONE
	var proj := PFProjectile2D.new()
	proj.manual_step_mode = true
	proj.speed_px = 2000.0
	proj.radius_px = 6.0
	proj.target_collision_mask = 64
	proj.environment_collision_mask = 1
	_sandbox.add_child(proj)
	proj.launch(atk["root"], a_asc, a_cmb, Vector2(20, 0), Vector2.RIGHT, dp_p, 1, 1)
	proj.step_projectile(0.05) # 20 -> 120 за один тик через тонкую стену на x=58!
	var proj_wall_ok: bool = proj.is_despawned and is_equal_approx((def["asc"] as PFAbilitySystemComponent).get_attribute_value("health"), 100.0)

	# 5. Ability-bound снаряд уничтожается при нормальном завершении способности (_on_end, §55)!
	var ab_bound := PFRangedCombatAbility.new()
	ab_bound.ability_id = "c24_bound_proj"
	ab_bound.ranged_mode = PFRangedCombatAbility.RangedMode.PROJECTILE
	ab_bound.release_delay_sec = 0.0
	ab_bound.recovery_sec = 0.04
	ab_bound.projectile_bound_to_ability = true
	ab_bound.projectile_speed_px = 50.0
	ab_bound.damage_profile = dp_p
	a_asc.grant_ability(ab_bound, 1, "c24")
	a_asc.try_activate_ability("c24_bound_proj")
	var bound_p: PFProjectile2D = a_cmb.get_active_projectiles()[0] if not a_cmb.get_active_projectiles().is_empty() else null
	_step_actors([atk], 0.05, 2) # Способность завершается нормально (_on_end) -> связанный снаряд обязан despawn!
	var bound_end_ok: bool = bound_p != null and bound_p.is_despawned

	# 6. Hit Stop Gating (§57): при ACTOR_COMBAT_FREEZE анимационное событие НЕ открывает окно!
	var hs_atk := PFAttackDefinition.new()
	hs_atk.attack_id = "c24_hs"
	hs_atk.startup_duration = 0.05
	hs_atk.active_duration = 0.10
	hs_atk.recovery_duration = 0.10
	var hw := PFAttackWindow.make("w_hs", PFAttackWindow.WindowType.HITBOX, 0.0, 0.2, PFAttackWindow.TimeSource.ANIMATION_EVENT_DRIVEN)
	hw.open_event_name = "hs_open"
	hs_atk.attack_windows = [hw]
	a_cmb.register_attack(hs_atk, {})
	a_cmb.try_start_attack("c24_hs")
	var hs_inst: PFAttackInstance = a_cmb.get_primary_active_attack()
	a_cmb.combat_time.trigger_hitstop(0.10, int(PFCombatTime.FreezePolicy.ACTOR_COMBAT_FREEZE))
	a_cmb._on_animation_event("hs_open", 0, {"normalized_event_time": 0.5})
	var hitstop_gate_ok: bool = not hs_inst.is_window_open("w_hs")
	a_cmb.combat_time.clear_hitstop()
	a_cmb.cancel_attack(0, "cleanup")

	_check(
		safe_replace_ok and reent_buf_ok and charge_rem_ok and proj_wall_ok and bound_end_ok and hitstop_gate_ok,
		"C24 (§§50-57 Buffer/Charge/Proj/HitStop): safe_replace=%s reent_buf=%s charge_rem=%s proj_wall=%s bound_end=%s hitstop_gate=%s" % [
			str(safe_replace_ok), str(reent_buf_ok), str(charge_rem_ok),
			str(proj_wall_ok), str(bound_end_ok), str(hitstop_gate_ok)
		]
	)


# ============================================================================== C25: MULTI-HZ ACCURACY & 10,000-OP STRESS (§§78, 80)
func _qa_c25_multi_hz_and_10k_stress() -> void:
	# 1. Multi-Hz (30/60/120/144/200 + uneven + large 0.08s) с короткой атакой 0.04/0.03/0.02s!
	var schedules: Array[Array] = [
		[1.0 / 30.0],
		[1.0 / 60.0],
		[1.0 / 120.0],
		[1.0 / 144.0],
		[1.0 / 200.0],
		[0.011, 0.029, 0.007, 0.034],
		[0.08], # Крупный шаг, перескакивающий короткое окно целиком!
	]
	var hp_results: Array[float] = []
	for sched in schedules:
		_reset_sandbox()
		var atk := _make_actor("C25_A", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
		var def := _make_actor("C25_D", Vector2(18, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64)
		await _wait_physics(1)
		var a_cmb: PFCombatComponent = atk["combat"]
		var d_asc: PFAbilitySystemComponent = def["asc"]
		var ad := PFAttackDefinition.new()
		ad.attack_id = "c25_short"
		ad.startup_duration = 0.03
		ad.active_duration = 0.02
		ad.recovery_duration = 0.02
		var hb := _make_circle_hb("hb", Vector2(18, 0), 12.0, "w")
		hb.collision_mask = 64
		ad.hitboxes = [hb]
		ad.damage_profile = PFDamageProfile.make("dp", 17.0, "damage.physical", 0.0, 0.0, 0.0)
		ad.damage_profile.source_scaling_factor = 0.0
		ad.damage_profile.armor_model = PFDamageProfile.ArmorModel.NONE
		ad.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
		ad.attack_windows = [PFAttackWindow.make("w", PFAttackWindow.WindowType.HITBOX, 0.03, 0.05, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["hb"]))]
		a_cmb.register_attack(ad, {})
		a_cmb.try_start_attack("c25_short")
		var t_acc: float = 0.0
		var si: int = 0
		while t_acc < 0.16:
			var sdt: float = float(sched[si % sched.size()])
			si += 1
			_step_actors([atk, def], sdt, 1)
			t_acc += sdt
		hp_results.append(snappedf(d_asc.get_attribute_value("health"), 0.01))

	var multi_hz_ok: bool = true
	for h in hp_results:
		if not is_equal_approx(h, 83.0):
			multi_hz_ok = false
			break

	# 2. 10,000+ боевых операций (Long-Run Stress §80): строгая ограниченность всех журналов, историй и резерваций!
	_reset_sandbox()
	var sa := _make_actor("C25_SA", Vector2(0, 0), "team.player", 999999.0, 9999.0, 0.0, 0.0, 128)
	var sd := _make_actor("C25_SD", Vector2(18, 0), "team.enemy", 999999.0, 9999.0, 0.0, 0.0, 64)
	await _wait_physics(1)
	var sc_a: PFCombatComponent = sa["combat"]
	var sc_d: PFCombatComponent = sd["combat"]
	var sa_asc: PFAbilitySystemComponent = sa["asc"]
	var sd_asc: PFAbilitySystemComponent = sd["asc"]
	sc_a.enable_frame_inspector = true

	var st_dp := PFDamageProfile.make("c25_st", 1.0, "damage.physical", 1.0, 1.0, 0.0)
	st_dp.source_scaling_factor = 0.0
	st_dp.armor_model = PFDamageProfile.ArmorModel.NONE
	var st_reg := PFHitRegistry.new()
	st_reg.repeat_policy = PFAttackDefinition.HitRepeatPolicy.UNLIMITED_BOUNDED
	st_reg.max_hits_per_target = 100000
	st_reg.max_total_hits = 100000

	var t0_us: int = Time.get_ticks_usec()
	var ops_done: int = 0
	for k in 10000:
		if k % 5 == 0:
			sc_d.defense_controller.start_parry(Vector2.LEFT)
			sc_d.defense_controller.step(0.016, float(k) * 0.016)
		var r := PFHitRequest.new()
		r.source_entity = sa["root"]
		r.source_asc = sa_asc
		r.source_combat = sc_a
		r.target_entity = sd["root"]
		r.target_entity_id = (sd["root"] as Node).get_instance_id()
		r.target_asc = sd_asc
		r.target_combat = sc_d
		r.hurtbox = sd["hurtbox"]
		r.damage_profile = st_dp
		r.hit_registry = st_reg
		r.tick_start_time = float(k) * 0.016
		r.tick_duration = 0.016
		r.estimated_contact_time = float(k) * 0.016 + 0.008
		PFHitResolver.resolve_hit(r)
		ops_done += 1
		if k % 5 == 0:
			sc_d.defense_controller.clear_all_defenses()
			sc_a.reaction_controller.clear_active_reaction("stress")
		if k % 50 == 0:
			sc_a.frame_inspector.record_frame(sc_a.get_combat_snapshot())
	var stress_ms: float = float(Time.get_ticks_usec() - t0_us) / 1000.0

	var stress_10k_ok: bool = (
		ops_done == 10000
		and sc_a.get_hit_history().size() <= PFCombatComponent.MAX_HIT_HISTORY
		and sc_d.get_hit_history().size() <= PFCombatComponent.MAX_HIT_HISTORY
		and sc_d.defense_controller.get_window_history().size() <= PFDefenseController.MAX_HISTORY_INTERVALS
		and sc_a.frame_inspector.get_frame_count() <= PFCombatFrameInspector.DEFAULT_MAX_FRAMES
		and st_reg.get_active_reservation_count() == 0
		and PFHitResolver._processed_hit_order.size() <= PFHitResolver.MAX_PROCESSED_HIT_IDS
	)
	metrics["stress_10k"] = {"ops": ops_done, "ms": stress_ms}

	_check(
		multi_hz_ok and stress_10k_ok,
		"C25 (§§78,80 Multi-Hz+10k Stress): 7_schedules_identical=%s (hps=%s) stress_10k=%s (%.1fms, bounded=true, resv=0)" % [
			str(multi_hz_ok), str(hp_results), str(stress_10k_ok), stress_ms
		]
	)


# ============================================================================== C26: COORDINATED PERF (1..100) & STUDIO READINESS (§§81-85)
func _qa_c26_coordinated_perf_and_studio_readiness() -> void:
	var counts: Array[int] = [1, 10, 25, 50, 100]
	var report: Array[String] = []
	var coord_data: Dictionary = {}

	for n_actors in counts:
		_reset_sandbox()
		var coord := PFCombatCoordinator2D.new()
		coord.simulation_mode = PFCombatCoordinator2D.CoordinatorSimulationMode.MANUAL
		coord.include_unregistered_scene_hurtboxes = false
		_sandbox.add_child(coord)

		var actors: Array[Dictionary] = []
		var shared_atk := PFAttackDefinition.new()
		shared_atk.attack_id = "c26_s"
		shared_atk.startup_duration = 0.02
		shared_atk.active_duration = 0.08
		shared_atk.recovery_duration = 0.05
		var hb := _make_circle_hb("hb", Vector2(14, 0), 10.0, "w")
		hb.collision_mask = 64
		shared_atk.hitboxes = [hb]
		shared_atk.damage_profile = PFDamageProfile.make("dp", 5.0, "damage.physical", 5.0, 5.0, 0.0)
		shared_atk.attack_windows = [PFAttackWindow.make("w", PFAttackWindow.WindowType.HITBOX, 0.02, 0.10, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["hb"]))]

		for i in n_actors:
			var team: String = "team.player" if (i % 2 == 0) else "team.enemy"
			var pos := Vector2(float((i / 2) * 32), float((i % 2) * 14))
			var rec := _make_actor("CS_%03d" % i, pos, team, 500.0, 50.0, 2.0, 10.0, 64)
			var cc: PFCombatComponent = rec["combat"]
			cc.register_attack(shared_atk, {})
			coord.register_combat_component(cc)
			actors.append(rec)
		await _wait_physics(1)
		coord.snapshot_initial_poses()

		var tick_us: Array[int] = []
		for f in 10:
			if f % 4 == 0:
				for rec in actors:
					(rec["combat"] as PFCombatComponent).try_start_attack("c26_s")
			var f0: int = Time.get_ticks_usec()
			for rec in actors:
				(rec["asc"] as PFAbilitySystemComponent).step_gameplay_tick(0.016)
			coord.step_coordinated_tick(0.016)
			tick_us.append(Time.get_ticks_usec() - f0)

		tick_us.sort()
		var sum_u: int = 0
		for u in tick_us:
			sum_u += u
		var avg_ms: float = (float(sum_u) / float(tick_us.size())) / 1000.0
		var p95_ms: float = float(tick_us[mini(tick_us.size() - 1, int(ceilf(float(tick_us.size()) * 0.95)) - 1)]) / 1000.0
		coord_data[n_actors] = {"avg_ms": avg_ms, "p95_ms": p95_ms}
		report.append("%d:%.2fms(p95=%.2f)" % [n_actors, avg_ms, p95_ms])

	# Studio Readiness & Zero-Side-Effect Preview (§§82-85) + Mira Light III preset check (§60)
	_reset_sandbox()
	var live_actor := _make_actor("C26_Live", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 64)
	var live_asc: PFAbilitySystemComponent = live_actor["asc"]
	var hp0: float = live_asc.get_attribute_value("health")
	var stam0: float = live_asc.get_attribute_value("stamina")
	var tags0: int = live_asc.tags.get_all_tags().size()

	var l3: PFAttackDefinition = PFStandardCombatLibrary.make_mira_light_3()
	var contract: Dictionary = PFCombatTimelineContract.build_from_attack(l3, PFStandardCombatLibrary.make_mira_combo_graph())
	var pv_act: Dictionary = PFCombatTimelineContract.evaluate_preview_at(l3, 0.12)
	var panel := PFCombatEditorPanel.new()
	_sandbox.add_child(panel)
	panel.set_active_attack(l3, PFStandardCombatLibrary.make_mira_combo_graph())
	panel.set_scrub_time(0.12)
	panel.set_scrub_time(0.35)
	var studio_ok: bool = (
		(not l3.end_on_animation_complete)
		and bool(contract["valid"])
		and (contract["tracks"] as Dictionary).has("phases")
		and (contract["tracks"] as Dictionary).has("hitbox_windows")
		and (contract["tracks"] as Dictionary).has("combo_windows")
		and String(pv_act["phase"]) == "ACTIVE"
		and bool(pv_act["has_active_hitbox"])
		and is_equal_approx(live_asc.get_attribute_value("health"), hp0)
		and is_equal_approx(live_asc.get_attribute_value("stamina"), stam0)
		and live_asc.tags.get_all_tags().size() == tags0
	)
	metrics["coordinated_scalability"] = coord_data
	print("[COMBAT COORDINATED SCALABILITY] %s" % " | ".join(report))

	_check(
		float((coord_data[1] as Dictionary)["avg_ms"]) < 2.0
		and float((coord_data[25] as Dictionary)["avg_ms"]) < 16.6
		and studio_ok,
		"C26 (§§81-85 Coord Perf & Studio): coord=[%s] studio_contract+0_side_effects=%s mira_l3_end_on_anim=false" % [
			", ".join(report), str(studio_ok)
		]
	)


# ============================================================================== C27: FULL END-TO-END §94 SCENARIO
func _qa_c27_full_e2e_v511_scenario() -> void:
	_reset_sandbox()
	var coord := PFCombatCoordinator2D.new()
	coord.simulation_mode = PFCombatCoordinator2D.CoordinatorSimulationMode.MANUAL
	_sandbox.add_child(coord)

	# 1. Мира (GAS + Combat + Frame Inspector) и движущийся Дозорный + вторая цель позади (должна быть спасена при парировании!)
	var mira := _make_actor("E2E_Mira", Vector2(0, 0), "team.player", 100.0, 30.0, 2.0, 15.0, 128)
	var watchman := _make_actor("E2E_Watchman", Vector2(36, 0), "team.enemy", 100.0, 40.0, 2.0, 15.0, 64, "rect", Vector2(14.0, 26.0))
	var bystander := _make_actor("E2E_Bystander", Vector2(44, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "rect", Vector2(14.0, 26.0))
	await _wait_physics(2)

	var m_cmb: PFCombatComponent = mira["combat"]
	var m_asc: PFAbilitySystemComponent = mira["asc"]
	var w_cmb: PFCombatComponent = watchman["combat"]
	var w_asc: PFAbilitySystemComponent = watchman["asc"]
	var b_asc: PFAbilitySystemComponent = bystander["asc"]
	m_cmb.enable_frame_inspector = true
	w_cmb.enable_frame_inspector = true

	m_cmb.set_facing_direction(Vector2.RIGHT)
	w_cmb.set_facing_direction(Vector2.LEFT)
	coord.register_combat_component(m_cmb)
	coord.register_combat_component(w_cmb)
	coord.register_combat_component(bystander["combat"])
	coord.snapshot_initial_poses()

	# Настраиваем короткое окно парирования Дозорного [0.002s, 0.012s) внутри 16.67ms тика!
	w_cmb.defense_profile.parry_startup_sec = 0.002
	w_cmb.defense_profile.parry_active_window_sec = 0.010
	w_cmb.defense_profile.perfect_parry_window_sec = 0.006
	w_cmb.defense_profile.parry_recovery_sec = 0.020
	w_cmb.defense_profile.parry_interrupts_attacker = true

	# Атака Миры через GAS с Stamina cost (12), коротким event-driven окном [0.20, 0.60] и быстрой вращательной дугой!
	var e2e_atk := PFAttackDefinition.new()
	e2e_atk.attack_id = "e2e_mira_arc"
	e2e_atk.startup_duration = 0.0
	e2e_atk.active_duration = 0.05
	e2e_atk.recovery_duration = 0.05
	e2e_atk.end_on_animation_complete = false
	var hb := PFHitboxDefinition.make_swept_weapon("e2e_fork", "item_root", "item_tip", 5.0, "w_arc")
	hb.collision_mask = 64
	hb.max_sweep_substeps = 24
	e2e_atk.hitboxes = [hb]
	e2e_atk.damage_profile = PFDamageProfile.make("e2e_dp", 22.0, "damage.physical.slash", 15.0, 18.0, 80.0)
	e2e_atk.damage_profile.cue_tag = "cue.combat.hit_light"
	var w_arc := PFAttackWindow.make("w_arc", PFAttackWindow.WindowType.HITBOX, 0.0, 0.05, PFAttackWindow.TimeSource.ANIMATION_EVENT_DRIVEN, PackedStringArray(["e2e_fork"]))
	w_arc.open_event_name = "arc_open"
	w_arc.close_event_name = "arc_close"
	e2e_atk.attack_windows = [w_arc]
	m_cmb.register_attack(e2e_atk, {"stamina": 12.0})

	var cues_fired := {"n": 0}
	(mira["cue"] as PFGameplayCueManager).cue_executed.connect(func(_t: String, _c: PFGameplayContext) -> void:
		cues_fired["n"] = int(cues_fired["n"]) + 1
	)

	# 2. Запускаем атаку Миры (списывает 12 Stamina!) и парирование Дозорного!
	var act_r: PFActivationResult = m_cmb.try_start_attack("e2e_mira_arc")
	var m_inst: PFAttackInstance = m_cmb.get_primary_active_attack()
	m_inst.animation_playback_instance_id = 511
	m_inst.has_registered_playback_instance = true
	w_cmb.defense_controller.start_parry(Vector2.LEFT)

	# Дозорный движется навстречу (36 -> 22), а Мира передаёт event-time geometry дуги!
	(watchman["root"] as Node2D).position = Vector2(22, 0)
	m_cmb._on_animation_event("arc_open", 511, {
		"normalized_event_time": 0.20,
		"event_geometry_source": "event_time_geometry",
		"event_geometry_validity": true,
		"event_geometry_pose": {"start": Vector2(0, 0), "end": Vector2(24, -22)},
	})
	m_cmb._on_animation_event("arc_close", 511, {
		"normalized_event_time": 0.65,
		"event_geometry_source": "event_time_geometry",
		"event_geometry_validity": true,
		"event_geometry_pose": {"start": Vector2(0, 0), "end": Vector2(46, 22)},
	})

	var results: Array[PFHitResult] = coord.step_coordinated_tick(0.01667)

	# 3. Проверяем полную цепочку §94:
	# - Stamina списана (100 -> 88);
	# - Watchman парировал удар в фактический момент контакта внутри [0.002, 0.012);
	# - Мира прервана парированием (`state.staggered`, `active_attacks == 0`, 0 остаточных тегов окна!);
	# - Вторая цель позади (Bystander) НЕ получила урон после прерывания Миры!
	# - Gameplay Cue сработал; Frame Inspector записал хронологический след тика!
	var parry_found: bool = false
	for r in results:
		if r.target == watchman["root"] and r.parried:
			parry_found = true
	var trace_text: String = m_cmb.frame_inspector.format_tick_trace_text()
	var e2e_ok: bool = (
		act_r.success
		and is_equal_approx(m_asc.get_attribute_value("stamina"), 88.0)
		and parry_found
		and is_equal_approx(w_asc.get_attribute_value("health"), 100.0)
		and is_equal_approx(b_asc.get_attribute_value("health"), 100.0)
		and m_cmb.get_active_attacks().is_empty()
		and m_asc.has_tag("state.staggered")
		and int(cues_fired["n"]) >= 1
		and m_cmb.frame_inspector.get_tick_event_log().size() >= 2
		and trace_text.find("PARRIED") >= 0
	)

	_check(
		e2e_ok,
		"C27 (§94 Full E2E v5.1.1): stam=%.0f parry=%s mira_interrupted=%s bystander_safe=%s cues=%d trace_evs=%d" % [
			m_asc.get_attribute_value("stamina"), str(parry_found),
			str(m_cmb.get_active_attacks().is_empty() and m_asc.has_tag("state.staggered")),
			str(is_equal_approx(b_asc.get_attribute_value("health"), 100.0)),
			int(cues_fired["n"]), m_cmb.frame_inspector.get_tick_event_log().size()
		]
	)


# ============================================================================== C28: WORLD VS LOCAL TIME, PARTIAL HITSTOP & STRICT COMPARATOR (§3.1, §3.6)
func _qa_c28_world_vs_local_time_and_comparator() -> void:
	_reset_sandbox()
	# 1. Двое бойцов с РАЗОШЕДШИМИСЯ локальными часами (A ранее пережил ACTOR_COMBAT_FREEZE 0.20с, B — нет).
	#    В одном мировом тике B бьёт раньше (frac ~ 0.15), A бьёт позже (frac ~ 0.85, но с локальным временем меньше B!).
	#    Координатор обязан отсортировать и разрешить B ПЕРВЫМ (по мировому времени, а не по отставшим часам A)!
	var coord := PFCombatCoordinator2D.new()
	coord.simulation_mode = PFCombatCoordinator2D.CoordinatorSimulationMode.MANUAL
	_sandbox.add_child(coord)

	var act_a := _make_actor("C28_A_Lagged", Vector2(0, 0), "team.player", 10.0, 20.0, 0.0, 0.0, 64)
	var act_b := _make_actor("C28_B_Fast", Vector2(18, 0), "team.enemy", 10.0, 20.0, 0.0, 0.0, 128)
	var cc_a: PFCombatComponent = act_a["combat"]
	var cc_b: PFCombatComponent = act_b["combat"]
	var asc_a: PFAbilitySystemComponent = act_a["asc"]
	var asc_b: PFAbilitySystemComponent = act_b["asc"]
	coord.register_combat_component(cc_a)
	coord.register_combat_component(cc_b)
	await _wait_physics(2)
	coord.snapshot_initial_poses()

	# Отстаём локальные часы A на 0.20с (ACTOR_COMBAT_FREEZE)
	cc_a.combat_time.trigger_hitstop(0.20, int(PFCombatTime.FreezePolicy.ACTOR_COMBAT_FREEZE), 1.0, 99)
	for _k in 10:
		coord.step_coordinated_tick(0.02)
	var clock_lag: float = cc_b.combat_time.get_gameplay_time() - cc_a.combat_time.get_gameplay_time()

	# A имеет частичный Hit Stop на первую половину следующего тика (0.01с из 0.02с), так что его удар срабатывает во 2-й половине тика!
	cc_a.combat_time.trigger_hitstop(0.01, int(PFCombatTime.FreezePolicy.ACTOR_COMBAT_FREEZE), 1.0, 100)

	var atk_a := PFAttackDefinition.new()
	atk_a.attack_id = "c28_late_a"
	atk_a.startup_duration = 0.002
	atk_a.active_duration = 0.008
	atk_a.recovery_duration = 0.02
	atk_a.priority = 10
	atk_a.damage_profile = PFDamageProfile.make("c28_da", 50.0, "damage.physical", 0.0, 0.0, 0.0)
	atk_a.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	var hb_a := _make_circle_hb("hb_a", Vector2(18, 0), 12.0, "wa", 128)
	atk_a.hitboxes = [hb_a]
	atk_a.attack_windows = [PFAttackWindow.make("wa", PFAttackWindow.WindowType.HITBOX, 0.002, 0.010, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["hb_a"]))]
	cc_a.register_attack(atk_a)

	var atk_b := PFAttackDefinition.new()
	atk_b.attack_id = "c28_early_b"
	atk_b.startup_duration = 0.0
	atk_b.active_duration = 0.004
	atk_b.recovery_duration = 0.02
	atk_b.priority = 10
	atk_b.damage_profile = PFDamageProfile.make("c28_db", 50.0, "damage.physical", 0.0, 0.0, 0.0)
	atk_b.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	var hb_b := _make_circle_hb("hb_b", Vector2(-18, 0), 12.0, "wb", 64)
	atk_b.hitboxes = [hb_b]
	atk_b.attack_windows = [PFAttackWindow.make("wb", PFAttackWindow.WindowType.HITBOX, 0.0, 0.004, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["hb_b"]))]
	cc_b.register_attack(atk_b)

	cc_a.try_start_attack("c28_late_a")
	cc_b.try_start_attack("c28_early_b")
	var res_duel: Array[PFHitResult] = coord.step_coordinated_tick(0.02)
	var b_won_world_order: bool = asc_a.has_tag("state.dead") and not asc_b.has_tag("state.dead") and not res_duel.is_empty() and res_duel[0].source == act_b["root"]

	# 2. Защитные окна цели оцениваются в ЛОКАЛЬНОМ времени цели даже при расхождении часов атакующего и защитника!
	var def_act := _make_actor("C28_Def", Vector2(140, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 256)
	var atk2 := _make_actor("C28_Atk2", Vector2(122, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 512)
	var cc_d: PFCombatComponent = def_act["combat"]
	var cc_k: PFCombatComponent = atk2["combat"]
	var dp_def := PFDefenseProfile.new()
	dp_def.parry_startup_sec = 0.002
	dp_def.parry_active_window_sec = 0.012
	dp_def.parry_recovery_sec = 0.02
	dp_def.parry_direction_mode = PFDefenseProfile.BlockDirectionMode.OMNIDIRECTIONAL
	cc_d.set_defense_profile(dp_def)
	coord.register_combat_component(cc_d)
	coord.register_combat_component(cc_k)
	await _wait_physics(2)
	coord.snapshot_initial_poses()

	# Сдвигаем часы атакующего относительно защитника (time_scale = 0.5 на 4 тика)
	cc_k.combat_time.time_scale = 0.5
	for _j in 4:
		coord.step_coordinated_tick(0.02)
	cc_k.combat_time.time_scale = 1.0

	var atk_k := PFAttackDefinition.new()
	atk_k.attack_id = "c28_k_hit"
	atk_k.startup_duration = 0.004
	atk_k.active_duration = 0.006
	atk_k.recovery_duration = 0.02
	atk_k.damage_profile = PFDamageProfile.make("c28_dk", 20.0, "damage.physical", 0.0, 0.0, 0.0)
	atk_k.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	atk_k.hitboxes = [_make_circle_hb("hb_k", Vector2(18, 0), 12.0, "wk", 256)]
	atk_k.attack_windows = [PFAttackWindow.make("wk", PFAttackWindow.WindowType.HITBOX, 0.004, 0.010, PFAttackWindow.TimeSource.TIME_DRIVEN, PackedStringArray(["hb_k"]))]
	cc_k.register_attack(atk_k)

	cc_d.defense_controller.start_parry(Vector2.LEFT)
	cc_k.try_start_attack("c28_k_hit")
	var res_parry: Array[PFHitResult] = coord.step_coordinated_tick(0.02)
	var diverged_parry_ok: bool = false
	for r in res_parry:
		if r.target == def_act["root"] and r.parried and absf(r.source_local_gameplay_time - r.target_local_gameplay_time) > 0.03:
			diverged_parry_ok = true

	# 3. Снаряд не использует собственный elapsed_time как world_contact_time (§3.1)
	var proj := PFProjectile2D.new()
	proj.projectile_id = "c28_bolt"
	proj.speed_px = 400.0
	proj.radius_px = 6.0
	proj.target_collision_mask = 256
	proj.environment_collision_mask = 0
	_sandbox.add_child(proj)
	var pdp := PFDamageProfile.make("c28_proj", 12.0, "damage.arcane", 0.0, 0.0, 0.0)
	pdp.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	proj.launch(atk2["root"], atk2["asc"], cc_k, Vector2(126, 0), Vector2.RIGHT, pdp, 1, 1)
	coord.register_projectile(proj)
	var res_proj: Array[PFHitResult] = coord.step_coordinated_tick(0.02)
	var proj_world_ok: bool = false
	for rp in res_proj:
		if rp.hitbox_id == "c28_bolt" and rp.world_contact_time >= coord.get_world_time() - 0.021 and rp.world_contact_time <= coord.get_world_time() + 0.001 and rp.world_contact_time > 0.25:
			proj_world_ok = true

	# 4. Строгая транзитивность компаратора на тройке с близкими временами (§3.6: 0.00000, 0.00004, 0.00008!)
	var r1 := PFHitRequest.new(); r1.world_contact_time = 1.00000; r1.has_world_contact_time = true; r1.source_stable_id = "z"; r1.compute_world_contact_quantized_key()
	var r2 := PFHitRequest.new(); r2.world_contact_time = 1.00004; r2.has_world_contact_time = true; r2.source_stable_id = "m"; r2.compute_world_contact_quantized_key()
	var r3 := PFHitRequest.new(); r3.world_contact_time = 1.00008; r3.has_world_contact_time = true; r3.source_stable_id = "a"; r3.compute_world_contact_quantized_key()
	var op1 := {"req": r1, "sort_time_key": r1.world_contact_quantized_key}
	var op2 := {"req": r2, "sort_time_key": r2.world_contact_quantized_key}
	var op3 := {"req": r3, "sort_time_key": r3.world_contact_quantized_key}
	var cmp12: bool = PFCombatCoordinator2D._compare_operations_deterministic(op1, op2)
	var cmp23: bool = PFCombatCoordinator2D._compare_operations_deterministic(op2, op3)
	var cmp13: bool = PFCombatCoordinator2D._compare_operations_deterministic(op1, op3)
	var cmp21: bool = PFCombatCoordinator2D._compare_operations_deterministic(op2, op1)
	var strict_weak_ok: bool = cmp12 and cmp23 and cmp13 and (not cmp21)

	_check(
		clock_lag > 0.15 and b_won_world_order and diverged_parry_ok and proj_world_ok and strict_weak_ok,
		"C28 (§3.1/§3.6 World vs Local Time & Strict Comparator): lag=%.2fs world_order=%s diverged_parry=%s proj_world=%s strict_cmp=%s" % [
			clock_lag, str(b_won_world_order), str(diverged_parry_ok), str(proj_world_ok), str(strict_weak_ok)
		]
	)


# ============================================================================== C29: PIECEWISE 0->90->0 ROUND-TRIP & ROTATING HURTBOX BOUNDS (§3.2, §3.3)
func _qa_c29_piecewise_roundtrip_and_rotating_hurtbox() -> void:
	_reset_sandbox()
	# 1. Траектория 0° -> 90° -> 0° (начало == концу!), цель на 90° (0, 40) ОБЯЗАНА быть поражена (§3.2)!
	var atk := _make_actor("C29_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var apex := _make_actor("C29_Apex90", Vector2(0, 40), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64, "circle", Vector2(6.0, 6.0))
	await _wait_physics(2)
	var space: PhysicsDirectSpaceState2D = host.get_world_2d().direct_space_state
	var hb := PFHitboxDefinition.make_swept_weapon("c29_rt", "item_root", "item_tip", 4.0, "w")
	hb.collision_mask = 64
	hb.max_sweep_substeps = 24
	hb.max_geometric_error_px = 1.0
	var rt_poses: Array[Dictionary] = [
		{"t": 0.0, "start": Vector2(0, 0), "end": Vector2(40, 0)},  # 0°
		{"t": 0.5, "start": Vector2(0, 0), "end": Vector2(0, 40)},  # 90° (здесь цель!)
		{"t": 1.0, "start": Vector2(0, 0), "end": Vector2(40, 0)},  # возврат в 0° (старт == конец!)
	]
	var rt_sw: Dictionary = PFSweptHitbox2D.execute_segment_sweep(
		space, hb,
		Vector2(0, 0), Vector2(40, 0), Vector2(0, 0), Vector2(40, 0),
		0.0, 1.0, atk["root"], atk["asc"], "w", "logical", false, -1.0, "", "", -999999, -1.0,
		false, false, [], rt_poses
	)
	var rt_tr: Dictionary = rt_sw["trace"] as Dictionary
	var rt_cands: Array = rt_sw["candidates"] as Array
	var roundtrip_ok: bool = (
		int(rt_tr["actual_intervals"]) >= 2
		and int(rt_tr["sample_count"]) >= 3
		and rt_cands.size() == 1
		and (rt_cands[0] as PFHitCandidate).target_entity == apex["root"]
	)

	# 2. Вращающийся длинный Rectangle Hurtbox 0° -> 180° (prev_bounds == curr_bounds горизонтально, но на 90° выметает +-30px по Y! §3.3)
	var rot_actor := _make_actor("C29_RotBar", Vector2(100, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 256, "rect", Vector2(60.0, 6.0))
	var rot_hb: PFHurtbox2D = rot_actor["hurtbox"]
	var snap := PFHurtboxSnapshot.new()
	(rot_actor["root"] as Node2D).rotation = 0.0
	snap.capture_from_hurtbox(rot_hb, 1, true, "init")
	(rot_actor["root"] as Node2D).rotation = PI * 0.98 # почти 180° (увеличенный угол, prev_bounds и curr_bounds плоские по Y!)
	snap.capture_from_hurtbox(rot_hb, 2, false, "")
	var sw_bounds: Rect2 = snap.get_swept_bounds()
	# На 90° вершина прямоугольника достигает y = +-30px -> консервативный swept_bounds обязан содержать (100, 28) и (100, -28)!
	var rot_bounds_ok: bool = sw_bounds.has_point(Vector2(100, 28)) and sw_bounds.has_point(Vector2(100, -28))

	_check(
		roundtrip_ok and rot_bounds_ok,
		"C29 (§3.2/§3.3 Piecewise 0->90->0 & Rotating Hurtbox Bounds): rt_samples=%d rt_hit=%d rot_bounds_h=%.1f" % [
			int(rt_tr["sample_count"]), rt_cands.size(), sw_bounds.size.y
		]
	)


# ============================================================================== C30: HONEST GEOMETRY ACCURACY CONTRACT (§3.4)
func _qa_c30_geometry_accuracy_contract() -> void:
	_reset_sandbox()
	var static_p: Dictionary = PFSweptHitbox2D.compute_adaptive_sweep_plan(
		Vector2(0, 0), Vector2(30, 0), Vector2(0, 0), Vector2(30, 0), 4.0, 1.0, 16, 200.0
	)
	var swept_p: Dictionary = PFSweptHitbox2D.compute_adaptive_sweep_plan(
		Vector2(0, 0), Vector2(30, -20), Vector2(0, 0), Vector2(30, 20), 4.0, 1.0, 32, 200.0
	)
	var budget_p: Dictionary = PFSweptHitbox2D.compute_adaptive_sweep_plan(
		Vector2(0, 0), Vector2(40, 0), Vector2(0, 0), Vector2(-40, 0), 3.0, 0.5, 3, 200.0
	)
	var ok: bool = (
		# Статика 0 движения: exact_discrete -> guaranteed_coverage == true, error == 0
		String(static_p["accuracy"]) == "exact_discrete"
		and bool(static_p["sampling_error_within_tolerance"])
		and bool(static_p["guaranteed_coverage"])
		and is_equal_approx(float(static_p["guaranteed_error_bound_px"]), 0.0)
		# Адаптивный многосэмпловый sweep: в допуске, но НЕ выдаётся за гарантированный аналитический CCD!
		and String(swept_p["accuracy"]) == "swept_adaptive"
		and bool(swept_p["sampling_error_within_tolerance"])
		and (not bool(swept_p["guaranteed_coverage"]))
		and float(swept_p["guaranteed_error_bound_px"]) >= 0.0
		and float(swept_p["estimated_error_px"]) >= 0.0
		# Превышение бюджета: ни tolerance, ни guaranteed_coverage, ни guaranteed_error_bound!
		and String(budget_p["accuracy"]) == "swept_budget_limited"
		and (not bool(budget_p["sampling_error_within_tolerance"]))
		and (not bool(budget_p["guaranteed_coverage"]))
		and float(budget_p["guaranteed_error_bound_px"]) < 0.0
	)
	_check(
		ok,
		"C30 (§3.4 Honest Geometry Accuracy Split): static_ccd=%s swept_tol=%s swept_ccd=%s budget_tol=%s" % [
			str(static_p["guaranteed_coverage"]), str(swept_p["sampling_error_within_tolerance"]),
			str(swept_p["guaranteed_coverage"]), str(budget_p["sampling_error_within_tolerance"])
		]
	)


# ============================================================================== C31: DODGE TIMING VS END-OF-TICK state.invulnerable (§3.5)
func _qa_c31_dodge_timing_vs_end_of_tick_tag() -> void:
	_reset_sandbox()
	var atk := _make_actor("C31_Atk", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var def := _make_actor("C31_Def", Vector2(20, 0), "team.enemy", 100.0, 30.0, 0.0, 0.0, 64)
	var cc_d: PFCombatComponent = def["combat"]
	var asc_d: PFAbilitySystemComponent = def["asc"]
	var dprof := PFDefenseProfile.new()
	dprof.dodge_startup_sec = 0.020
	dprof.dodge_iframe_duration_sec = 0.050
	dprof.dodge_recovery_sec = 0.020
	cc_d.set_defense_profile(dprof)

	# Запускаем Dodge и делаем один длинный тик dt=0.030:
	# К концу тика (t=0.030) Dodge УЖЕ вошёл в IFRAMES и навесил тег state.invulnerable (owner=defense:dodge_iframe),
	# но в момент контакта t=0.005 (до startup 0.020) i-frames ещё НЕ действовали!
	cc_d.defense_controller.start_dodge(Vector2.RIGHT)
	cc_d.defense_controller.step(0.030, 0.0)
	var has_dodge_tag_at_end: bool = asc_d.has_tag("state.invulnerable")

	var req := PFHitRequest.new()
	req.source_entity = atk["root"]; req.source_asc = atk["asc"]; req.source_combat = atk["combat"]
	req.target_entity = def["root"]; req.target_entity_id = (def["root"] as Node).get_instance_id()
	req.target_asc = asc_d; req.target_combat = cc_d; req.hurtbox = def["hurtbox"]
	req.damage_profile = PFDamageProfile.make("c31_d", 20.0, "damage.physical", 0.0, 0.0, 0.0)
	req.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	req.damage_profile.can_be_dodged = true
	req.tick_start_time = 0.0
	req.tick_duration = 0.030
	req.estimated_contact_time = 0.005
	req.target_local_gameplay_time = 0.005
	req.has_target_local_gameplay_time = true
	req.event_time = 0.005

	var plan_early: Dictionary = cc_d.defense_controller.evaluate_defense_plan(req, Vector2.LEFT)
	var early_hits_honestly: bool = int(plan_early["outcome"]) == PFHitResult.HitOutcome.HIT

	# Теперь проверяем t=0.025 (внутри [0.020, 0.030)) -> обязан быть DODGED!
	req.estimated_contact_time = 0.025
	req.target_local_gameplay_time = 0.025
	var plan_in_iframes: Dictionary = cc_d.defense_controller.evaluate_defense_plan(req, Vector2.LEFT)
	var in_iframe_dodged: bool = int(plan_in_iframes["outcome"]) == PFHitResult.HitOutcome.DODGED

	# И наконец, при добавлении ВНЕШНЕГО источника state.invulnerable даже в t=0.005 -> IMMUNE!
	var ext_h: int = asc_d.tags.add_tag_owned("state.invulnerable", "buff:divine_shield", "effect", "ext:shield")
	req.estimated_contact_time = 0.005
	req.target_local_gameplay_time = 0.005
	var plan_ext: Dictionary = cc_d.defense_controller.evaluate_defense_plan(req, Vector2.LEFT)
	var ext_immune_ok: bool = int(plan_ext["outcome"]) == PFHitResult.HitOutcome.IMMUNE
	asc_d.tags.remove_tag_handle(ext_h)

	_check(
		has_dodge_tag_at_end and early_hits_honestly and in_iframe_dodged and ext_immune_ok,
		"C31 (§3.5 Dodge Timing vs End-of-Tick Tag): end_tag=%s early_hit=%s iframe_dodge=%s ext_immune=%s" % [
			str(has_dodge_tag_at_end), str(early_hits_honestly), str(in_iframe_dodged), str(ext_immune_ok)
		]
	)


# ============================================================================== C32: REAL PFAnimationController2D HYBRID INTEGRATION (§3.7)
func _qa_c32_real_hybrid_animation_event_integration() -> void:
	_reset_sandbox()
	# Создаём НАСТОЯЩИЙ PFAnimationController2D + PFPixelSkeleton2D + PFLayeredAnimator2D (не ручные вызовы _on_animation_event!)
	var actor_d := _make_actor("C32_HybridHero", Vector2(0, 0), "team.player", 100.0, 30.0, 0.0, 0.0, 128)
	var root_n: Node2D = actor_d["root"]
	var cc: PFCombatComponent = actor_d["combat"]

	var sk := PFPixelSkeleton2D.new()
	sk.name = "Skel"
	sk.profile = PFRigProfile.new()
	root_n.add_child(sk)

	var lanim := PFLayeredAnimator2D.new()
	lanim.name = "LayeredAnim"
	root_n.add_child(lanim)

	var ctrl := PFAnimationController2D.new()
	ctrl.name = "AnimCtrl"
	ctrl.skeleton_path = NodePath("../Skel")
	ctrl.animator_path = NodePath("../LayeredAnim")
	ctrl.display_mode = PFAnimationController2D.DisplayMode.PROCEDURAL
	root_n.add_child(ctrl)

	# Строим реальный PFPixelPoseClip с двумя парами событий OPEN -> CLOSE внутри ОДНОГО шага анимации (dur=0.20s, step=0.18s)!
	var clip := PFPixelPoseClip.new()
	clip.clip_name = "c32_double_flash"
	clip.duration = 0.20
	clip.loop = false
	var p0 := PFPixelPose.new(); p0.arm_near = Vector2(-55.0, 10.0)
	var p1 := PFPixelPose.new(); p1.arm_near = Vector2(45.0, 15.0)
	var p2 := PFPixelPose.new(); p2.arm_near = Vector2(-20.0, 20.0)
	clip.keyframes = [
		{"time": 0.0, "pose": p0, "ease": "linear"},
		{"time": 0.5, "pose": p1, "ease": "linear"},
		{"time": 1.0, "pose": p2, "ease": "linear"},
	]
	clip.events = [
		{"time": 0.15, "name": "hb_open", "category": "gameplay", "socket": "item_tip"},
		{"time": 0.35, "name": "hb_close", "category": "gameplay", "socket": "item_tip"},
		{"time": 0.60, "name": "hb_open", "category": "gameplay", "socket": "item_tip"},
		{"time": 0.80, "name": "hb_close", "category": "gameplay", "socket": "item_tip"},
	]
	lanim.register_pose_clip(clip)
	lanim.add_pose_layer("base", 0, PFPixelPose.MASK_ALL, false)
	lanim.add_pose_layer("upper", 10, PFPixelPose.MASK_ALL, false)
	ctrl.rebind_components(lanim, sk, null)
	ctrl.step_pipeline(0.016)

	# Привязываем реальный контроллер к PFCombatComponent!
	cc.bind_animation_controller(ctrl)

	var atk := PFAttackDefinition.new()
	atk.attack_id = "c32_real_anim_atk"
	atk.animation_clip = "c32_double_flash"
	atk.animation_layer = "upper"
	atk.startup_duration = 0.0
	atk.active_duration = 0.20
	atk.recovery_duration = 0.05
	atk.end_on_animation_complete = false
	atk.damage_profile = PFDamageProfile.make("c32_dmg", 15.0, "damage.physical", 0.0, 0.0, 0.0)
	atk.damage_profile.critical_policy = PFDamageProfile.CriticalPolicy.NEVER_CRIT
	var sw_hb := PFHitboxDefinition.make_swept_weapon("c32_blade", "item_root", "item_tip", 6.0, "w_anim")
	sw_hb.collision_mask = 64
	atk.hitboxes = [sw_hb]
	var w_ev := PFAttackWindow.make("w_anim", PFAttackWindow.WindowType.HITBOX, 0.0, 0.20, PFAttackWindow.TimeSource.ANIMATION_EVENT_DRIVEN, PackedStringArray(["c32_blade"]))
	w_ev.open_event_name = "hb_open"
	w_ev.close_event_name = "hb_close"
	atk.attack_windows = [w_ev]
	cc.register_attack(atk)

	# Запускаем атаку (она сама запускает реальный клип в PFAnimationController2D и получает реальный playback_instance_id!)
	var ar: PFActivationResult = cc.try_start_attack("c32_real_anim_atk")
	var inst: PFAttackInstance = cc.get_primary_active_attack()
	var real_pid: int = inst.animation_playback_instance_id if inst != null else 0

	# Продвигаем РЕАЛЬНЫЙ PFAnimationController2D одним шагом 0.18с -> он сам сгенерирует 4 события (2 пары OPEN/CLOSE)!
	ctrl.step_pipeline(0.18)

	var trans: Array[Dictionary] = inst.window_transitions if inst != null else []
	var open_occs: Array[int] = []
	var all_event_sampled: bool = trans.size() == 4
	for tr in trans:
		if String(tr.get("transition_type", "")) == "OPEN":
			open_occs.append(int(tr.get("window_occurrence_id", 0)))
		var gsrc: String = String(tr.get("event_geometry_source", ""))
		if not (gsrc == "event_time_sampled" or gsrc == "event_time_interpolated") or not bool(tr.get("event_geometry_validity", false)):
			all_event_sampled = false

	# Реконструкция интервалов должна выдать 2 РАЗДЕЛЬНЫХ интервала с разными occurrence_id и реальными intermediate_poses!
	var ivs: Array[Dictionary] = cc._reconstruct_event_window_intervals(inst, w_ev, 0.18) if inst != null else []
	var two_intervals_ok: bool = (
		ivs.size() == 2
		and int(ivs[0]["occurrence_id"]) != int(ivs[1]["occurrence_id"])
		and float(ivs[0]["t1"]) < float(ivs[1]["t0"])
		and (ivs[0]["intermediate_poses"] as Array).size() >= 2
		and (ivs[1]["intermediate_poses"] as Array).size() >= 2
	)

	# Проверяем честный fallback: событие БЕЗ исторического клипа обязано маркироваться "final_pose_fallback", valid=false (§3.7)!
	var fb_info: Dictionary = cc._build_event_geometry_info(inst, {"clip": ""}, 0.05)
	var honest_fallback_ok: bool = String(fb_info.get("source", "")) == "final_pose_fallback" and not bool(fb_info.get("valid", true))

	_check(
		ar.success and real_pid > 0 and open_occs.size() == 2 and open_occs[0] != open_occs[1] and all_event_sampled and two_intervals_ok and honest_fallback_ok,
		"C32 (§3.7 Real Hybrid Animation Integration): pid=%d trans=%d ivs=%d sampled=%s fallback_honest=%s" % [
			real_pid, trans.size(), ivs.size(), str(all_event_sampled), str(honest_fallback_ok)
		]
	)
