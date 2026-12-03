@tool
class_name PFHitResolver
extends RefCounted
## Единый авторитетный конвейер разрешения попаданий (Pixel Forge v5.1.1, §§13, 26-49, 67-69).
##
## Ключевые гарантии v5.1.1:
## 1. Идемпотентность Hit Request: первичная защита на самом экземпляре `req._processed_once` +
##    ограниченный кольцевой реестр Hit ID (защита от повторного воспроизведения даже после >512 ударов! §37);
## 2. Hit Registry Reservation (AVAILABLE -> RESERVED -> CONSUMED): резервируется ДО отправки `hit.detected`,
##    исключая обход ONCE_PER_ATTACK через реентрантное создание второго PFHitRequest (§38);
## 3. Полная повторная валидация цели, атакующего, Hurtbox и Attack Instance после каждого внешнего callback (§41);
## 4. Защита `custom_calculator` (§42): в режиме FORMULA_ONLY пользовательская формула НЕ может обойти
##    Immunity, Dodge, Parry, Block Scale, Hurtbox Immunity, NaN/Inf и min/max ограничения;
## 5. Единая GAS-транзакция `apply_resolved_damage` для Guard + Shield + Health + Poise (§§43-44);
## 6. Точная математика Shield Absorption (§45): `actual_shield_damage` != `shield_absorbed` при mul != 1.0;
## 7. Multi-component immunity (§46), min_damage != chip на Full Block (§47), согласованные события Chip Damage (§48),
##    единая детекция смерти после On-Hit Effects без дублирования Kill Event (§49)!

static var _next_hit_id: int = 1
static var _next_op_token: int = 1
static var _processed_hit_ids: Dictionary = {}
static var _processed_hit_order: Array[int] = []
const MAX_PROCESSED_HIT_IDS := 512


static func allocate_hit_id() -> int:
	var hid: int = _next_hit_id
	_next_hit_id += 1
	return hid


static func allocate_operation_token() -> int:
	var tok: int = _next_op_token
	_next_op_token += 1
	return tok


static func _mark_hit_id_processed(hid: int) -> bool:
	if hid <= 0:
		return true
	if _processed_hit_ids.has(hid):
		return false
	_processed_hit_ids[hid] = true
	_processed_hit_order.append(hid)
	if _processed_hit_order.size() > MAX_PROCESSED_HIT_IDS:
		var old_h: int = _processed_hit_order.pop_front()
		_processed_hit_ids.erase(old_h)
	return true


## Детерминированная сортировка кандидатов (включает attack_priority, source_stable_id, window_occurrence_id! §33):
## contact_time_01 ASC -> attack_priority DESC -> hitbox_priority DESC -> hurtbox_priority DESC ->
## source_stable_id ASC -> target_stable_id ASC -> window_occurrence_id ASC -> candidate_id ASC.
static func sort_candidates_deterministic(candidates: Array[PFHitCandidate], attack_priority: int = 10) -> Array[PFHitCandidate]:
	var sorted: Array[PFHitCandidate] = candidates.duplicate()
	for c in sorted:
		if c != null and c.attack_priority == 10 and attack_priority != 10:
			c.attack_priority = attack_priority
	sorted.sort_custom(func(a: PFHitCandidate, b: PFHitCandidate) -> bool:
		if absf(a.contact_time_01 - b.contact_time_01) > 0.0001:
			return a.contact_time_01 < b.contact_time_01
		if a.attack_priority != b.attack_priority:
			return a.attack_priority > b.attack_priority
		if a.hitbox_priority != b.hitbox_priority:
			return a.hitbox_priority > b.hitbox_priority
		if a.hurtbox_priority != b.hurtbox_priority:
			return a.hurtbox_priority > b.hurtbox_priority
		if a.source_stable_id != b.source_stable_id:
			return a.source_stable_id < b.source_stable_id
		if a.target_stable_id != b.target_stable_id:
			return a.target_stable_id < b.target_stable_id
		if a.window_occurrence_id != b.window_occurrence_id:
			return a.window_occurrence_id < b.window_occurrence_id
		return a.candidate_id < b.candidate_id
	)
	return sorted


## Выбирает лучший (приоритетный) Hurtbox для каждой логической группы попадания (§39):
## учитывает `repeat_policy` (разные Attack Windows / Window Occurrences / Hit Groups НЕ схлопываются вместе!).
static func collapse_multi_hurtbox_per_target(
	candidates: Array[PFHitCandidate],
	allow_multi_hurtbox: bool,
	repeat_policy: PFAttackDefinition.HitRepeatPolicy = PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ATTACK
) -> Array[PFHitCandidate]:
	if allow_multi_hurtbox or candidates.size() <= 1:
		return candidates
	var best_by_bucket: Dictionary = {}
	var order: Array[String] = []
	for c in candidates:
		var bucket: String = _make_collapse_bucket(c, repeat_policy)
		if not best_by_bucket.has(bucket):
			best_by_bucket[bucket] = c
			order.append(bucket)
		else:
			var cur: PFHitCandidate = best_by_bucket[bucket] as PFHitCandidate
			if c.hurtbox_priority > cur.hurtbox_priority or (c.hurtbox_priority == cur.hurtbox_priority and c.contact_time_01 < cur.contact_time_01):
				best_by_bucket[bucket] = c
	var out: Array[PFHitCandidate] = []
	for bk in order:
		out.append(best_by_bucket[bk] as PFHitCandidate)
	return out


static func _make_collapse_bucket(c: PFHitCandidate, repeat_policy: PFAttackDefinition.HitRepeatPolicy) -> String:
	match repeat_policy:
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_ACTIVE_WINDOW:
			var w_part: String = ("%s#%d" % [c.window_id, c.window_occurrence_id]) if c.window_occurrence_id > 0 else c.window_id
			return "%d:w:%s" % [c.target_entity_id, w_part]
		PFAttackDefinition.HitRepeatPolicy.ONCE_PER_HIT_GROUP, PFAttackDefinition.HitRepeatPolicy.REPEAT_AFTER_INTERVAL:
			return "%d:g:%s" % [c.target_entity_id, c.hit_group]
		PFAttackDefinition.HitRepeatPolicy.UNLIMITED_BOUNDED:
			return "%d:c:%d" % [c.target_entity_id, c.candidate_id]
	return "%d" % c.target_entity_id


## Разрешает единичный PFHitRequest по полному авторитетному конвейеру v5.1.1.
static func resolve_hit(req: PFHitRequest) -> PFHitResult:
	var res := PFHitResult.new()
	if req == null:
		res.outcome = PFHitResult.HitOutcome.REJECTED
		res.failure_reason = "null_request"
		res.rejection_code = "STALE_HIT_REQUEST"
		return res

	if req.hit_id <= 0:
		req.hit_id = allocate_hit_id()
	if req.operation_token <= 0:
		req.operation_token = allocate_operation_token()
	res.hit_id = req.hit_id
	res.attack_instance_id = req.attack_instance_id
	res.ability_activation_id = req.ability_activation_id
	res.window_occurrence_id = req.window_occurrence_id
	res.source = req.source_entity
	res.target = req.target_entity
	res.source_name = req.source_entity.name if (req.source_entity != null and is_instance_valid(req.source_entity)) else ""
	res.target_name = req.target_entity.name if (req.target_entity != null and is_instance_valid(req.target_entity)) else ""
	res.target_entity_id = req.target_entity_id
	res.simulation_tick = req.simulation_tick
	res.detection_time = req.detection_time if req.detection_time > 0.0 else req.event_time
	res.estimated_contact_time = req.estimated_contact_time if req.tick_duration > 0.0 else req.event_time
	res.resolution_time = req.resolution_time if req.resolution_time > 0.0 else req.event_time
	res.world_simulation_tick = req.world_simulation_tick
	res.world_contact_fraction = req.world_contact_fraction
	res.world_contact_time = req.world_contact_time if req.has_world_contact_time else res.estimated_contact_time
	res.source_local_gameplay_time = req.source_local_gameplay_time if req.has_world_contact_time else res.estimated_contact_time
	res.target_local_gameplay_time = req.target_local_gameplay_time if req.has_target_local_gameplay_time else res.estimated_contact_time
	res.contact_time_accuracy = req.contact_time_accuracy
	res.event_time = res.estimated_contact_time

	var cand: PFHitCandidate = req.candidate
	if cand != null:
		res.hitbox_id = cand.hitbox_id
		res.hurtbox_id = cand.hurtbox_id
		res.body_region = cand.body_region
		res.contact_position = cand.contact_position
		res.contact_normal = cand.contact_normal
		res.attack_direction = cand.attack_direction
		res.geometry_source = cand.geometry_source
		res.geometry_accuracy = cand.geometry_accuracy
		res.sweep_sample_count = cand.sweep_sample_count
		res.estimated_geom_error_px = cand.estimated_geom_error_px
		res.guaranteed_error_bound_px = cand.guaranteed_error_bound_px
		res.sampling_error_within_tolerance = cand.sampling_error_within_tolerance
		res.guaranteed_coverage = cand.guaranteed_coverage
		res.geometry_errors = cand.geometry_errors.duplicate(true)
		if res.window_occurrence_id <= 0:
			res.window_occurrence_id = cand.window_occurrence_id

	# 1. Идемпотентная защита от повторной обработки Hit Request (независимо от размера глобальной истории! §37)
	if req._processed_once:
		res.outcome = PFHitResult.HitOutcome.REJECTED
		res.failure_reason = "duplicate_hit_id"
		res.rejection_code = "DUPLICATE_HIT_REQUEST"
		return res
	if not _mark_hit_id_processed(req.hit_id):
		req._processed_once = true
		res.outcome = PFHitResult.HitOutcome.REJECTED
		res.failure_reason = "duplicate_hit_id"
		res.rejection_code = "DUPLICATE_HIT_REQUEST"
		return res
	req._processed_once = true
	req._last_result_id = res.hit_id

	# 2. Проверка срока допустимости запроса, цели и жизненного цикла атаки (§13, §37, §41)
	if req.valid_until_tick >= 0:
		var live_tick: int = req.simulation_tick
		if req.source_combat != null and is_instance_valid(req.source_combat) and req.source_combat.get("combat_time") != null:
			var ct_obj: Variant = req.source_combat.get("combat_time")
			if ct_obj != null and ct_obj.has_method("get_combat_tick"):
				live_tick = maxi(live_tick, int(ct_obj.call("get_combat_tick")))
		if live_tick > req.valid_until_tick:
			res.outcome = PFHitResult.HitOutcome.REJECTED
			res.failure_reason = "stale_request_tick_expired"
			res.rejection_code = "STALE_HIT_REQUEST"
			return res

	if req.target_entity == null or not is_instance_valid(req.target_entity):
		res.outcome = PFHitResult.HitOutcome.INVALID_TARGET
		res.failure_reason = "target_invalid_or_freed"
		res.rejection_code = "TARGET_REMOVED"
		return res

	if req.hurtbox != null and (not is_instance_valid(req.hurtbox) or not req.hurtbox.is_hurtbox_active()):
		res.outcome = PFHitResult.HitOutcome.INVALID_TARGET
		res.failure_reason = "hurtbox_disabled_or_removed"
		res.rejection_code = "TARGET_REMOVED"
		return res

	if not req.is_projectile and req.attack_instance != null:
		if req.attack_instance.is_terminated():
			var grace_ok: bool = req.allow_natural_completion_grace and req.attack_instance.current_phase == PFAttackInstance.Phase.COMPLETED
			if not grace_ok:
				res.outcome = PFHitResult.HitOutcome.CANCELLED
				res.failure_reason = "attack_already_terminated"
				res.rejection_code = "ATTACK_CANCELLED_BEFORE_CONTACT" if req.attack_instance.current_phase != PFAttackInstance.Phase.COMPLETED else "INVALID_ATTACK_INSTANCE"
				return res

	var src_asc: PFAbilitySystemComponent = req.source_asc as PFAbilitySystemComponent if (req.source_asc != null and is_instance_valid(req.source_asc)) else null
	var tgt_asc: PFAbilitySystemComponent = req.target_asc as PFAbilitySystemComponent if (req.target_asc != null and is_instance_valid(req.target_asc)) else null
	var src_combat: Node = req.source_combat if (req.source_combat != null and is_instance_valid(req.source_combat)) else null
	var tgt_combat: Node = req.target_combat if (req.target_combat != null and is_instance_valid(req.target_combat)) else null

	# 3. Hit Registry RESERVATION до внешних callbacks (AVAILABLE -> RESERVED, §38)!
	var reservation_id: int = 0
	if req.hit_registry != null:
		var rsv: Dictionary = req.hit_registry.reserve_hit(
			req.target_entity_id,
			res.estimated_contact_time,
			req.window_id,
			req.hit_group,
			res.hurtbox_id,
			res.window_occurrence_id
		)
		if not bool(rsv["allowed"]):
			res.outcome = PFHitResult.HitOutcome.ALREADY_HIT
			res.failure_reason = String(rsv["reason"])
			res.rejection_code = String(rsv.get("code", "ALREADY_HIT"))
			_emit_combat_event(src_asc, "event.combat.hit.rejected", 0.0, res.to_dict(), req.combat_context)
			return res
		reservation_id = int(rsv["reservation_id"])

	# Событие геометрического обнаружения столкновения (ДО защиты/урона; право удара УЖЕ зарезервировано!)
	var src_was_dead_before_detect: bool = (src_asc != null and is_instance_valid(src_asc) and src_asc.has_tag("state.dead"))
	_emit_combat_event(src_asc, "event.combat.hit.detected", 0.0, res.to_dict(), req.combat_context)

	# 3b. Повторная валидация после `event.combat.hit.detected` (§41)!
	var post_detect_rej: Dictionary = _revalidate_after_callback(req, src_asc, tgt_asc, src_was_dead_before_detect)
	if not post_detect_rej.is_empty():
		if req.hit_registry != null and reservation_id > 0:
			req.hit_registry.release_reservation(reservation_id)
		res.outcome = int(post_detect_rej["outcome"]) as PFHitResult.HitOutcome
		res.failure_reason = String(post_detect_rej["reason"])
		res.rejection_code = String(post_detect_rej["code"])
		_emit_combat_event(src_asc, "event.combat.hit.rejected", 0.0, res.to_dict(), req.combat_context)
		return res

	# Обновляем ссылки на случай удаления в callback
	src_asc = req.source_asc as PFAbilitySystemComponent if (req.source_asc != null and is_instance_valid(req.source_asc)) else null
	tgt_asc = req.target_asc as PFAbilitySystemComponent if (req.target_asc != null and is_instance_valid(req.target_asc)) else null
	src_combat = req.source_combat if (req.source_combat != null and is_instance_valid(req.source_combat)) else null
	tgt_combat = req.target_combat if (req.target_combat != null and is_instance_valid(req.target_combat)) else null

	# 4. Чистая оценка Defense Resolution в момент контакта (без преждевременной мутации ресурсов, §§22-24, 44!)
	var def_res: Dictionary = {
		"outcome": PFHitResult.HitOutcome.HIT,
		"damage_scale": 1.0,
		"poise_scale": 1.0,
		"knockback_scale": 1.0,
		"guard_broken": false,
		"perfect_parry": false,
		"perfect_dodge": false,
		"guard_attribute": "",
		"guard_cost": 0.0,
		"guard_delta": 0.0,
		"reason": "",
		"already_committed": false,
	}
	if tgt_combat != null and tgt_combat.has_method("evaluate_incoming_defense_plan"):
		def_res = tgt_combat.call("evaluate_incoming_defense_plan", req) as Dictionary
	elif tgt_combat != null and tgt_combat.has_method("evaluate_incoming_defense"):
		def_res = tgt_combat.call("evaluate_incoming_defense", req) as Dictionary
		def_res["already_committed"] = true
	elif tgt_asc != null and tgt_asc.has_tag("state.invulnerable"):
		def_res["outcome"] = PFHitResult.HitOutcome.IMMUNE
		def_res["damage_scale"] = 0.0
		def_res["poise_scale"] = 0.0
		def_res["reason"] = "state_invulnerable"

	# Ревалидация цели после пользовательской custom_defense_policy (могла убить/удалить цель!)
	if not is_instance_valid(req.target_entity):
		if req.hit_registry != null and reservation_id > 0:
			req.hit_registry.release_reservation(reservation_id)
		res.outcome = PFHitResult.HitOutcome.INVALID_TARGET
		res.failure_reason = "target_freed_in_defense"
		res.rejection_code = "TARGET_REMOVED"
		return res

	var outcome: PFHitResult.HitOutcome = int(def_res.get("outcome", int(PFHitResult.HitOutcome.HIT))) as PFHitResult.HitOutcome
	res.outcome = outcome
	res.blocked = (outcome == PFHitResult.HitOutcome.BLOCKED)
	res.parried = (outcome == PFHitResult.HitOutcome.PARRIED)
	res.perfect_parry = bool(def_res.get("perfect_parry", false))
	res.dodged = (outcome == PFHitResult.HitOutcome.DODGED)
	res.perfect_dodge = bool(def_res.get("perfect_dodge", false))
	res.immune = (outcome == PFHitResult.HitOutcome.IMMUNE)
	res.guard_broken = bool(def_res.get("guard_broken", false))
	res.actual_guard_delta = float(def_res.get("guard_delta", 0.0))
	if res.guard_broken:
		res.outcome = PFHitResult.HitOutcome.GUARD_BREAK

	# 5. Завершаем резервирование в Hit Registry (RESERVED -> CONSUMED или AVAILABLE по политике защиты!)
	var consume_hit: bool = true
	var atk_def: PFAttackDefinition = req.attack_definition
	if atk_def != null:
		if res.blocked:
			consume_hit = atk_def.consume_hit_on_blocked
		elif res.parried:
			consume_hit = atk_def.consume_hit_on_parried
		elif res.immune:
			consume_hit = atk_def.consume_hit_on_immune
		elif res.dodged:
			consume_hit = atk_def.consume_hit_on_dodged
	if req.hit_registry != null and reservation_id > 0:
		req.hit_registry.commit_reservation(reservation_id, res.estimated_contact_time, consume_hit, res.get_outcome_name())

	var dp: PFDamageProfile = req.damage_profile
	var dmg_scale: float = float(def_res.get("damage_scale", 1.0))
	var poise_scale: float = float(def_res.get("poise_scale", 1.0))
	var kb_scale: float = float(def_res.get("knockback_scale", 1.0))

	# 6. Расчёт урона и ЕДИНОЕ атомарное применение Guard + Shield + Health + Poise через GAS (§§42-47)!
	var was_alive_before: bool = (tgt_asc == null) or (not tgt_asc.has_tag("state.dead") and tgt_asc.get_attribute_value("health", 1.0) > 0.0001)
	var eff_poise_dmg: float = 0.0
	if dp != null:
		res.poise_damage = dp.poise_damage * req.poise_scale * poise_scale * (req.hurtbox.poise_multiplier if req.hurtbox != null else 1.0)
		res.guard_damage = dp.guard_damage * (req.hurtbox.guard_multiplier if req.hurtbox != null else 1.0)
		if (res.is_accepted_hit() or res.blocked) and res.poise_damage > 0.0001 and tgt_asc != null and is_instance_valid(tgt_asc):
			var stag_res: float = clampf(tgt_asc.get_attribute_value("stagger_resistance", 0.0), 0.0, 0.95) if tgt_asc.has_attribute("stagger_resistance") else 0.0
			eff_poise_dmg = res.poise_damage * (1.0 - stag_res)
		_calculate_and_apply_damage(req, res, dp, src_asc, tgt_asc, dmg_scale, def_res, eff_poise_dmg)
	elif not bool(def_res.get("already_committed", false)) and tgt_asc != null and is_instance_valid(tgt_asc):
		var guard_attr_np: String = String(def_res.get("guard_attribute", ""))
		var guard_cost_np: float = float(def_res.get("guard_cost", 0.0))
		if guard_attr_np != "" and guard_cost_np > 0.0001:
			var g_only: Dictionary = tgt_asc.apply_resolved_damage({
				"source_id": "combat_guard",
				"guard_attribute": guard_attr_np,
				"guard_damage": guard_cost_np,
				"final_damage": 0.0,
				"poise_damage": 0.0,
			})
			res.actual_guard_delta = float(g_only.get("actual_guard_delta", 0.0))

	# Применяем побочные эффекты защиты (block stun, guard break тег, perfect dodge stamina restore)
	if not bool(def_res.get("already_committed", false)) and tgt_combat != null and is_instance_valid(tgt_combat) and tgt_combat.has_method("commit_incoming_defense_side_effects"):
		tgt_combat.call("commit_incoming_defense_side_effects", def_res)

	var died_from_main_dmg: bool = false
	if was_alive_before and tgt_asc != null and is_instance_valid(tgt_asc):
		if tgt_asc.has_tag("state.dead") or (tgt_asc.has_attribute("health") and tgt_asc.get_attribute_value("health") <= 0.0001):
			died_from_main_dmg = true
			res.killed_target = true

	# 7. Применяем дополнительные Gameplay Effects профиля (on_hit / on_critical / on_block / on_parry)
	if dp != null and tgt_asc != null and is_instance_valid(tgt_asc):
		var gctx: PFGameplayContext = req.combat_context.sync_to_gameplay_context() if req.combat_context != null else PFGameplayContext.new()
		if res.is_accepted_hit():
			_apply_effect_list(dp.on_hit_effects, src_asc, tgt_asc, gctx, res)
			if res.critical_hit:
				_apply_effect_list(dp.on_critical_effects, src_asc, tgt_asc, gctx, res)
		elif res.blocked:
			_apply_effect_list(dp.on_block_effects, src_asc, tgt_asc, gctx, res)
		elif res.parried and src_asc != null and is_instance_valid(src_asc):
			_apply_effect_list(dp.on_parry_effects, tgt_asc, src_asc, gctx, res)

	# 7b. Повторная проверка смерти после On-Hit / On-Critical Effects (единый цикл смерти, 0 потерянных/дублированных Kill! §49)
	if was_alive_before and not died_from_main_dmg and tgt_asc != null and is_instance_valid(tgt_asc):
		if tgt_asc.has_tag("state.dead") or (tgt_asc.has_attribute("health") and tgt_asc.get_attribute_value("health") <= 0.0001):
			res.killed_target = true
			res.killed_by_on_hit_effect = true

	# 8. Реакция цели (Poise уже применён транзакционно! Не списываем его повторно!) или прерывание атакующего при Parry
	if res.parried:
		if src_combat != null and is_instance_valid(src_combat) and src_combat.has_method("on_attack_parried"):
			src_combat.call("on_attack_parried", req, res)
	elif (res.is_accepted_hit() or res.blocked) and tgt_combat != null and is_instance_valid(tgt_combat) and tgt_combat.has_method("apply_incoming_hit_reaction"):
		if res.blocked:
			res.knockback_vector = res.attack_direction * ((dp.knockback_strength if dp != null else 80.0) * kb_scale)
		tgt_combat.call("apply_incoming_hit_reaction", res, req)

	# 9. Фиксация результата в PFAttackInstance (для Hit Confirm в Combo Controller!)
	if req.attack_instance != null:
		req.attack_instance.record_hit_result(res)

	# 10. Единые согласованные боевые Gameplay Events (§29, §48: Chip Damage уведомляет ОБЕ стороны!)
	var res_dict: Dictionary = res.to_dict()
	if res.is_accepted_hit():
		_emit_combat_event(src_asc, "event.combat.hit.accepted", res.actual_total_damage, res_dict, req.combat_context)
		_emit_combat_event(tgt_asc, "event.combat.hit.accepted", res.actual_total_damage, res_dict, req.combat_context)
		if res.actual_total_damage > 0.0001:
			_emit_combat_event(src_asc, "event.combat.damage.dealt", res.actual_total_damage, res_dict, req.combat_context)
			_emit_combat_event(tgt_asc, "event.combat.damage.received", res.actual_total_damage, res_dict, req.combat_context)
	elif res.blocked:
		_emit_combat_event(tgt_asc, "event.combat.block", res.blocked_damage, res_dict, req.combat_context)
		_emit_combat_event(src_asc, "event.combat.block", res.blocked_damage, res_dict, req.combat_context)
		if res.actual_total_damage > 0.0001:
			_emit_combat_event(src_asc, "event.combat.damage.dealt", res.actual_total_damage, res_dict, req.combat_context)
			_emit_combat_event(tgt_asc, "event.combat.damage.received", res.actual_total_damage, res_dict, req.combat_context)
	elif res.parried:
		_emit_combat_event(tgt_asc, "event.combat.parry", 1.0 if res.perfect_parry else 0.5, res_dict, req.combat_context)
		_emit_combat_event(src_asc, "event.combat.parry", 1.0 if res.perfect_parry else 0.5, res_dict, req.combat_context)
	elif res.dodged:
		_emit_combat_event(tgt_asc, "event.combat.dodge", 1.0 if res.perfect_dodge else 0.5, res_dict, req.combat_context)
	else:
		_emit_combat_event(src_asc, "event.combat.hit.rejected", 0.0, res_dict, req.combat_context)

	if res.guard_broken:
		_emit_combat_event(tgt_asc, "event.combat.guard_break", res.guard_damage, res_dict, req.combat_context)
		_emit_combat_event(src_asc, "event.combat.guard_break", res.guard_damage, res_dict, req.combat_context)
	if res.staggered:
		_emit_combat_event(tgt_asc, "event.combat.stagger", res.poise_damage, res_dict, req.combat_context)
	if res.knockback_vector.length() > 0.01:
		_emit_combat_event(tgt_asc, "event.combat.knockback", res.knockback_vector.length(), res_dict, req.combat_context)
	if res.killed_target:
		_emit_combat_event(src_asc, "event.combat.kill", res.actual_health_damage, res_dict, req.combat_context)
		_emit_combat_event(tgt_asc, "event.combat.kill", res.actual_health_damage, res_dict, req.combat_context)

	# 11. Уведомляем Combat Components для Cues, Hit Stop и истории
	if src_combat != null and is_instance_valid(src_combat) and src_combat.has_method("_on_resolved_hit_as_attacker"):
		src_combat.call("_on_resolved_hit_as_attacker", res, req)
	if tgt_combat != null and is_instance_valid(tgt_combat) and tgt_combat.has_method("_on_resolved_hit_as_defender"):
		tgt_combat.call("_on_resolved_hit_as_defender", res, req)

	return res


## Полная реентрантная проверка цели, атакующего, ASC, Hurtbox и смены команды после внешних callbacks (§41).
static func _revalidate_after_callback(
	req: PFHitRequest,
	src_asc: PFAbilitySystemComponent,
	tgt_asc: PFAbilitySystemComponent,
	src_was_dead_before_detect: bool = false
) -> Dictionary:
	if req.target_entity == null or not is_instance_valid(req.target_entity):
		return {"outcome": PFHitResult.HitOutcome.INVALID_TARGET, "reason": "target_freed_in_detected", "code": "TARGET_REMOVED"}
	if req.target_asc != null and not is_instance_valid(req.target_asc):
		return {"outcome": PFHitResult.HitOutcome.INVALID_TARGET, "reason": "target_asc_freed_in_detected", "code": "TARGET_REMOVED"}
	if tgt_asc != null and is_instance_valid(tgt_asc) and tgt_asc.has_tag("state.dead"):
		return {"outcome": PFHitResult.HitOutcome.INVALID_TARGET, "reason": "target_died_before_resolution", "code": "TARGET_REMOVED"}
	if req.hurtbox != null and (not is_instance_valid(req.hurtbox) or not req.hurtbox.is_hurtbox_active()):
		return {"outcome": PFHitResult.HitOutcome.INVALID_TARGET, "reason": "hurtbox_disabled_in_detected", "code": "TARGET_REMOVED"}
	if not req.is_projectile:
		if req.source_entity != null and not is_instance_valid(req.source_entity):
			return {"outcome": PFHitResult.HitOutcome.CANCELLED, "reason": "attacker_removed_in_detected", "code": "ATTACK_CANCELLED_BEFORE_CONTACT"}
		if src_asc != null and is_instance_valid(src_asc) and src_asc.has_tag("state.dead"):
			if req.attack_instance != null or not src_was_dead_before_detect:
				return {"outcome": PFHitResult.HitOutcome.CANCELLED, "reason": "attacker_died_in_detected", "code": "ATTACK_CANCELLED_BEFORE_CONTACT"}
		if req.attack_instance != null and req.attack_instance.is_terminated():
			var grace_ok: bool = req.allow_natural_completion_grace and req.attack_instance.current_phase == PFAttackInstance.Phase.COMPLETED
			if not grace_ok:
				return {"outcome": PFHitResult.HitOutcome.CANCELLED, "reason": "attack_cancelled_in_detected", "code": "ATTACK_CANCELLED_BEFORE_CONTACT"}
	# Проверка смены команды или blocked_target_tags в callback
	if req.candidate != null and req.candidate.hitbox_definition != null:
		var owner_id: int = req.source_entity.get_instance_id() if (req.source_entity != null and is_instance_valid(req.source_entity)) else 0
		var rej_f: String = PFHitbox2D._validate_candidate_filters(
			req.candidate.hitbox_definition, src_asc, tgt_asc, req.hurtbox, owner_id, req.target_entity_id
		)
		if rej_f != "":
			return {"outcome": PFHitResult.HitOutcome.REJECTED, "reason": "post_callback_filter:" + rej_f, "code": "INVALID_DEFENSE_STATE"}
	return {}


static func _sanitize_finite(val: float, fallback: float = 0.0) -> float:
	if is_nan(val) or is_inf(val):
		return fallback
	return val


static func _calculate_and_apply_damage(
	req: PFHitRequest,
	res: PFHitResult,
	dp: PFDamageProfile,
	src_asc: PFAbilitySystemComponent,
	tgt_asc: PFAbilitySystemComponent,
	defense_dmg_scale: float,
	def_plan: Dictionary,
	eff_poise_dmg: float
) -> void:
	# Детерминированный seeded RNG (ZERO зависимости от simulation_tick! §69)
	var rng := RandomNumberGenerator.new()
	var base_seed: int = req.rng_seed
	if base_seed == 0 and src_asc != null and src_asc.rng_seed != 0:
		base_seed = src_asc.rng_seed
	if base_seed == 0 and tgt_asc != null and tgt_asc.rng_seed != 0:
		base_seed = tgt_asc.rng_seed
	if base_seed != 0:
		var src_k: String = src_asc.get_stable_actor_key() if src_asc != null else res.source_name
		var tgt_k: String = tgt_asc.get_stable_actor_key() if tgt_asc != null else res.target_name
		var local_hit_seq: int = req.hit_registry.get_total_hits() if req.hit_registry != null else 0
		rng.seed = PFAbilitySystemComponent._compute_deterministic_seed(
			base_seed, src_k, tgt_k, dp.profile_id,
			req.attack_instance_id, local_hit_seq, 0,
			PFAbilitySystemComponent._mix_str_u64(0, req.rng_stream_id)
		)
	else:
		rng.randomize()

	var eff_def_scale: float = clampf(_sanitize_finite(defense_dmg_scale, 1.0), 0.0, 1.0)
	var guard_attr: String = "" if bool(def_plan.get("already_committed", false)) else String(def_plan.get("guard_attribute", ""))
	var guard_cost: float = 0.0 if bool(def_plan.get("already_committed", false)) else maxf(0.0, float(def_plan.get("guard_cost", 0.0)))

	# Пользовательская формула урона (§42: ОБЯЗАТЕЛЬНАЯ защита от обхода Immunity/Dodge/Parry/Block/NaN!)
	if dp.custom_calculator.is_valid():
		var custom_out: Variant = dp.custom_calculator.call(dp, req, src_asc, tgt_asc, rng)
		if custom_out is Dictionary and not (custom_out as Dictionary).is_empty():
			var cd: Dictionary = custom_out as Dictionary
			var raw_req: float = float(cd.get("requested_damage", dp.base_damage))
			var raw_calc: float = float(cd.get("calculated_damage", raw_req))
			var invalid_num: bool = is_nan(raw_req) or is_inf(raw_req) or is_nan(raw_calc) or is_inf(raw_calc)
			if invalid_num:
				res.rejection_code = "INVALID_CUSTOM_DAMAGE"
				res.failure_reason = "custom_calculator_returned_nan_or_inf"
			var clean_req: float = maxf(0.0, _sanitize_finite(raw_req, 0.0))
			var clean_calc: float = _sanitize_finite(raw_calc, 0.0)
			if not dp.allow_negative_damage_as_heal:
				clean_calc = maxf(0.0, clean_calc)

			res.requested_damage = clean_req
			res.critical_hit = bool(cd.get("critical_hit", false)) and not res.immune and not res.dodged and not res.parried
			var primary_dt: String = dp.damage_type_tag if dp.damage_type_tag != "" else "damage.physical"
			res.damage_types = PackedStringArray([primary_dt])

			var final_custom: float = clean_calc
			if dp.custom_calculator_mode == PFDamageProfile.CustomCalculatorMode.FORMULA_ONLY:
				# Обязательные правила защиты (Immunity / Dodge / Parry / Hurtbox Immunity / Block Scale / Constraints)
				var hb_imm: bool = req.hurtbox != null and req.hurtbox.is_immune_to_damage_type(primary_dt)
				if res.immune or res.dodged or res.parried or hb_imm or invalid_num:
					res.prevented_damage = clean_req
					final_custom = 0.0
				else:
					var after_blk: float = final_custom * eff_def_scale
					res.blocked_damage = maxf(0.0, final_custom - after_blk)
					if eff_def_scale <= 0.00001:
						final_custom = 0.0 # Полный блок не получает фантомный min_damage (§47)!
					elif not dp.allow_negative_damage_as_heal:
						final_custom = clampf(after_blk, dp.min_damage, dp.max_damage)
					else:
						final_custom = minf(after_blk, dp.max_damage)
					res.prevented_damage = res.blocked_damage
			else:
				# FULL_OVERRIDE_EXPLICIT: всё равно отсекаем NaN/Inf и clamp к max_damage!
				if invalid_num:
					final_custom = 0.0
				elif not dp.allow_negative_damage_as_heal:
					final_custom = clampf(final_custom, 0.0, dp.max_damage)

			res.calculated_damage = final_custom
			res.damage_breakdown.append({
				"damage_type": primary_dt,
				"requested": clean_req,
				"calculated": final_custom,
				"blocked": res.blocked_damage,
				"mitigated": 0.0,
				"immune": res.immune or res.dodged or res.parried,
				"custom": true,
			})
			_apply_damage_and_resources_to_gas(tgt_asc, dp, res, final_custom, guard_attr, guard_cost, eff_poise_dmg)
			return

	# Определяем критический удар один раз на Hit Request (воспроизводимо через seeded RNG!)
	var is_crit: bool = false
	var crit_mult: float = 1.0
	if not res.immune and not res.dodged and not res.parried:
		match dp.critical_policy:
			PFDamageProfile.CriticalPolicy.ALWAYS_CRIT:
				is_crit = true
			PFDamageProfile.CriticalPolicy.NEVER_CRIT:
				is_crit = false
			PFDamageProfile.CriticalPolicy.FIXED_CHANCE:
				is_crit = rng.randf() < clampf(dp.fixed_crit_chance, 0.0, 1.0)
			PFDamageProfile.CriticalPolicy.USE_SOURCE_ATTRIBUTE:
				var cc: float = clampf(_read_attr(src_asc, req.captured_source_attributes, dp.crit_chance_attribute, 0.0), 0.0, 1.0)
				if cc > 0.0001:
					is_crit = rng.randf() < cc
		if is_crit:
			var cm: float = _sanitize_finite(_read_attr(src_asc, req.captured_source_attributes, dp.crit_multiplier_attribute, dp.default_crit_multiplier), dp.default_crit_multiplier)
			crit_mult = cm if cm > 0.001 else dp.default_crit_multiplier
	res.critical_hit = is_crit

	# Проходим по всем компонентам урона (§31, §46: частичный иммунитет подавляет ТОЛЬКО иммунный компонент!)
	var components: Array[Dictionary] = dp.get_all_components()
	var total_requested: float = 0.0
	var total_calculated: float = 0.0
	var total_mitigated: float = 0.0
	var total_blocked: float = 0.0
	var total_prevented: float = 0.0
	var dtypes := PackedStringArray()
	var safe_dmg_scale: float = maxf(0.0, _sanitize_finite(req.damage_scale, 1.0))

	for comp in components:
		var dt_tag: String = String(comp.get("damage_type", "damage.physical"))
		if not dtypes.has(dt_tag):
			dtypes.append(dt_tag)

		var raw: float = _sanitize_finite(float(comp.get("base_damage", 0.0)), 0.0)
		var src_attr: String = String(comp.get("source_scaling_attribute", ""))
		var src_fac: float = _sanitize_finite(float(comp.get("source_scaling_factor", 0.0)), 0.0)
		if src_attr != "" and absf(src_fac) > 0.00001:
			raw += _sanitize_finite(_read_attr(src_asc, req.captured_source_attributes, src_attr, 0.0), 0.0) * src_fac
		var tgt_attr: String = String(comp.get("target_scaling_attribute", ""))
		var tgt_fac: float = _sanitize_finite(float(comp.get("target_scaling_factor", 0.0)), 0.0)
		if tgt_attr != "" and absf(tgt_fac) > 0.00001 and tgt_asc != null:
			raw += _sanitize_finite(tgt_asc.get_attribute_value(tgt_attr, 0.0), 0.0) * tgt_fac

		raw *= safe_dmg_scale
		if is_crit:
			raw *= crit_mult
		var region_mul: float = req.hurtbox.get_damage_multiplier_for_type(dt_tag) if req.hurtbox != null else 1.0
		var pre_def: float = maxf(0.0, _sanitize_finite(raw * region_mul, 0.0)) if not dp.allow_negative_damage_as_heal else _sanitize_finite(raw * region_mul, 0.0)
		total_requested += pre_def

		# Проверка иммунитета конкретного компонента или полной защиты (Dodge / Parry / Immune)
		var comp_immune: bool = res.immune or res.dodged or res.parried or (req.hurtbox != null and req.hurtbox.is_immune_to_damage_type(dt_tag))
		if comp_immune:
			total_prevented += pre_def
			res.damage_breakdown.append({
				"damage_type": dt_tag, "requested": pre_def, "calculated": 0.0, "mitigated": 0.0, "blocked": 0.0, "prevented": pre_def, "immune": true
			})
			continue

		# Defense Resolution (Block reduction)
		var after_def: float = pre_def * eff_def_scale
		var blk_amt: float = maxf(0.0, pre_def - after_def)
		total_blocked += blk_amt

		# Полный блок / нулевой scale не должен превращаться в фантомный min_damage (§47)!
		if eff_def_scale <= 0.00001:
			res.damage_breakdown.append({
				"damage_type": dt_tag,
				"requested": pre_def,
				"calculated": 0.0,
				"mitigated": 0.0,
				"blocked": blk_amt,
				"prevented": blk_amt,
				"immune": false,
			})
			continue

		# Armor & Resistance
		var after_armor: float = after_def
		var is_true: bool = dp.ignore_armor_for_true_damage and dp.is_true_damage_type(dt_tag)
		var comp_uses_armor: bool = bool(comp.get("use_armor", PFGameplayTagContainer.tag_matches_hierarchy(dt_tag, "damage.physical")))
		if not is_true and tgt_asc != null:
			if comp_uses_armor and dp.armor_model != PFDamageProfile.ArmorModel.NONE and dp.armor_attribute != "" and tgt_asc.has_attribute(dp.armor_attribute):
				var raw_armor: float = maxf(0.0, _sanitize_finite(tgt_asc.get_attribute_value(dp.armor_attribute, 0.0), 0.0))
				var pen_pct: float = clampf(_sanitize_finite(float(comp.get("armor_penetration_percent", dp.armor_penetration_percent)), 0.0), 0.0, 1.0)
				var pen_flat: float = maxf(0.0, _sanitize_finite(float(comp.get("armor_penetration_flat", dp.armor_penetration_flat)), 0.0))
				var eff_armor: float = maxf(0.0, raw_armor * (1.0 - pen_pct) - pen_flat) * dp.armor_factor
				match dp.armor_model:
					PFDamageProfile.ArmorModel.FLAT_REDUCTION:
						after_armor = after_armor - eff_armor
					PFDamageProfile.ArmorModel.PERCENTAGE_REDUCTION:
						var pct: float = clampf(eff_armor * 0.01, 0.0, dp.armor_max_percent_reduction)
						after_armor = after_armor * (1.0 - pct)
					PFDamageProfile.ArmorModel.ARMOR_CURVE:
						var k: float = maxf(1.0, dp.armor_curve_k)
						after_armor = after_armor * (k / (k + eff_armor))

			var res_attr: String = String(comp.get("resistance_attribute", ""))
			if res_attr != "" and tgt_asc.has_attribute(res_attr):
				var res_val: float = _sanitize_finite(tgt_asc.get_attribute_value(res_attr, 0.0), 0.0)
				var res_pen: float = clampf(_sanitize_finite(float(comp.get("resistance_penetration", dp.resistance_penetration)), 0.0), 0.0, 1.0)
				var eff_res: float = clampf(res_val - res_pen, -1.0, 0.95)
				after_armor *= (1.0 - eff_res)

		if not dp.allow_negative_damage_as_heal:
			var eff_min: float = dp.min_damage if (pre_def > 0.00001 and not res.blocked) else 0.0
			after_armor = clampf(after_armor, eff_min, dp.max_damage)
		var mit_amt: float = maxf(0.0, after_def - after_armor)
		total_mitigated += mit_amt
		total_calculated += after_armor
		res.damage_breakdown.append({
			"damage_type": dt_tag,
			"requested": pre_def,
			"calculated": after_armor,
			"mitigated": mit_amt,
			"blocked": blk_amt,
			"prevented": mit_amt + blk_amt,
			"immune": false,
		})

	res.damage_types = dtypes
	res.requested_damage = total_requested
	res.calculated_damage = total_calculated
	res.mitigated_damage = total_mitigated
	res.blocked_damage = total_blocked
	res.prevented_damage = total_prevented + total_mitigated + total_blocked

	var apply_dmg: float = total_calculated if (total_calculated > 0.00001 and not res.immune and not res.dodged and not res.parried) else 0.0
	_apply_damage_and_resources_to_gas(tgt_asc, dp, res, apply_dmg, guard_attr, guard_cost, eff_poise_dmg)


static func _apply_damage_and_resources_to_gas(
	tgt_asc: PFAbilitySystemComponent,
	dp: PFDamageProfile,
	res: PFHitResult,
	final_dmg: float,
	guard_attr: String,
	guard_cost: float,
	eff_poise_dmg: float
) -> void:
	if tgt_asc == null or not is_instance_valid(tgt_asc):
		return
	var need_any: bool = (final_dmg > 0.00001) or (guard_attr != "" and guard_cost > 0.00001) or (eff_poise_dmg > 0.00001)
	if not need_any:
		return

	var applied: Dictionary = tgt_asc.apply_resolved_damage({
		"source_id": dp.profile_id if dp != null else "combat_damage",
		"guard_attribute": guard_attr,
		"guard_damage": guard_cost,
		"final_damage": final_dmg,
		"absorb_with_shield": dp.absorb_with_shield if dp != null else true,
		"shield_damage_multiplier": dp.shield_damage_multiplier if dp != null else 1.0,
		"poise_damage": eff_poise_dmg,
	})
	if guard_attr != "" and guard_cost > 0.00001:
		res.actual_guard_delta = float(applied.get("actual_guard_delta", 0.0))
	res.actual_shield_delta = float(applied.get("actual_shield_delta", 0.0))
	res.actual_shield_damage = float(applied.get("actual_shield_damage", 0.0))
	res.shield_absorbed = float(applied.get("shield_absorbed", 0.0))
	res.actual_health_delta = float(applied.get("actual_health_delta", 0.0))
	res.actual_health_damage = float(applied.get("actual_health_damage", 0.0))
	res.overkill = float(applied.get("overkill", 0.0))
	res.actual_poise_delta = float(applied.get("actual_poise_delta", 0.0))
	# §45 & §48:
	# - actual_total_damage      = входящий урон, реально применённый к цели (shield_absorbed + actual_health_damage)
	# - combined_resource_damage = суммарная потеря ресурсов (actual_shield_damage + actual_health_damage)
	res.actual_total_damage = res.shield_absorbed + res.actual_health_damage
	res.combined_resource_damage = res.actual_shield_damage + res.actual_health_damage


static func _apply_effect_list(
	effects: Array[PFGameplayEffect],
	src_asc: PFAbilitySystemComponent,
	tgt_asc: PFAbilitySystemComponent,
	gctx: PFGameplayContext,
	res: PFHitResult
) -> void:
	for ge in effects:
		if ge == null or tgt_asc == null or not is_instance_valid(tgt_asc):
			continue
		var sp: PFGameplayEffectSpec = src_asc.make_effect_spec(ge, gctx) if (src_asc != null and is_instance_valid(src_asc)) else tgt_asc.make_effect_spec(ge, gctx)
		var er: Dictionary = tgt_asc.apply_effect_spec_to_self_ex(sp)
		var eh: int = int(er.get("active_effect_handle", 0))
		if eh > 0:
			res.applied_effect_handles.append(eh)


static func _read_attr(asc: PFAbilitySystemComponent, captured: Dictionary, attr_id: String, fallback: float) -> float:
	if attr_id == "":
		return fallback
	if captured.has(attr_id):
		return float(captured[attr_id])
	if asc != null and is_instance_valid(asc) and asc.has_attribute(attr_id):
		return asc.get_attribute_value(attr_id, fallback)
	return fallback


static func _emit_combat_event(
	asc: PFAbilitySystemComponent,
	tag: String,
	mag: float,
	payload: Dictionary,
	combat_ctx: PFCombatContext
) -> void:
	if asc == null or not is_instance_valid(asc):
		return
	var gctx: PFGameplayContext = combat_ctx.sync_to_gameplay_context() if combat_ctx != null else null
	asc.send_gameplay_event(tag, mag, payload, gctx)
