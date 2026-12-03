@tool
class_name PFHitResolver
extends RefCounted
## Единый авторитетный конвейер разрешения попаданий (Pixel Forge v5.1, §§26-34, 68-69).
##
## Порядок конвейера (§26):
##   1. Duplicate Hit ID & Target Validity Guard
##   2. Hit Registry Validation (с разделением collision vs accepted hit)
##   3. Defense Resolution (Dodge -> Immunity -> Parry -> Block / Guard Break)
##   4. Multi-Component Damage Calculation (Base -> Scaling -> Crit (seeded RNG!) -> Weak Point -> Defense Scale -> Armor -> Resistance -> Shield -> Health Clamp & Overkill)
##   5. Transactional GAS Application (Shield, Health, On-Hit/On-Crit/On-Block/On-Parry Gameplay Effects)
##   6. Hit Result Construction & Recording
##   7. Gameplay Events (event.combat.hit.accepted/rejected, event.combat.damage.dealt/received, block/parry/dodge/guard_break/stagger/knockback/kill)
##   8. Hit Reactions & Parry Attacker Interrupt
##   9. Gameplay Cues & Hit Stop (100% logic-independent when decorative!)

static var _next_hit_id: int = 1
## Ограниченный кольцевой реестр уже обработанных Hit ID (защита от повторной обработки одного Hit ID при реентрантности! §94)
static var _processed_hit_ids: Dictionary = {}
static var _processed_hit_order: Array[int] = []
const MAX_PROCESSED_HIT_IDS := 512


static func allocate_hit_id() -> int:
	var hid: int = _next_hit_id
	_next_hit_id += 1
	return hid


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


## Детерминированная сортировка нескольких кандидатов внутри одного тика (§68):
## contact_time_01 ASC -> attack_priority DESC -> hitbox_priority DESC -> hurtbox_priority DESC -> target_stable_id ASC -> candidate_id ASC.
static func sort_candidates_deterministic(candidates: Array[PFHitCandidate], attack_priority: int = 10) -> Array[PFHitCandidate]:
	var sorted: Array[PFHitCandidate] = candidates.duplicate()
	sorted.sort_custom(func(a: PFHitCandidate, b: PFHitCandidate) -> bool:
		if absf(a.contact_time_01 - b.contact_time_01) > 0.0001:
			return a.contact_time_01 < b.contact_time_01
		if a.hitbox_priority != b.hitbox_priority:
			return a.hitbox_priority > b.hitbox_priority
		if a.hurtbox_priority != b.hurtbox_priority:
			return a.hurtbox_priority > b.hurtbox_priority
		if a.target_stable_id != b.target_stable_id:
			return a.target_stable_id < b.target_stable_id
		return a.candidate_id < b.candidate_id
	)
	var _unused_p: int = attack_priority
	return sorted


## Выбирает лучший (приоритетный) Hurtbox для каждой цели, если allow_multi_hurtbox_same_target == false (§15-16).
static func collapse_multi_hurtbox_per_target(candidates: Array[PFHitCandidate], allow_multi_hurtbox: bool) -> Array[PFHitCandidate]:
	if allow_multi_hurtbox or candidates.size() <= 1:
		return candidates
	var best_by_entity: Dictionary = {}
	var order: Array[int] = []
	for c in candidates:
		var eid: int = c.target_entity_id
		if not best_by_entity.has(eid):
			best_by_entity[eid] = c
			order.append(eid)
		else:
			var cur: PFHitCandidate = best_by_entity[eid] as PFHitCandidate
			if c.hurtbox_priority > cur.hurtbox_priority or (c.hurtbox_priority == cur.hurtbox_priority and c.contact_time_01 < cur.contact_time_01):
				best_by_entity[eid] = c
	var out: Array[PFHitCandidate] = []
	for eid in order:
		out.append(best_by_entity[eid] as PFHitCandidate)
	return out


## Разрешает единичный PFHitRequest по полному авторитетному конвейеру §26.
static func resolve_hit(req: PFHitRequest) -> PFHitResult:
	var res := PFHitResult.new()
	if req == null:
		res.outcome = PFHitResult.HitOutcome.REJECTED
		res.failure_reason = "null_request"
		return res

	if req.hit_id <= 0:
		req.hit_id = allocate_hit_id()
	res.hit_id = req.hit_id
	res.attack_instance_id = req.attack_instance_id
	res.ability_activation_id = req.ability_activation_id
	res.source = req.source_entity
	res.target = req.target_entity
	res.source_name = req.source_entity.name if (req.source_entity != null and is_instance_valid(req.source_entity)) else ""
	res.target_name = req.target_entity.name if (req.target_entity != null and is_instance_valid(req.target_entity)) else ""
	res.target_entity_id = req.target_entity_id
	res.simulation_tick = req.simulation_tick
	res.event_time = req.event_time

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

	# 1. Защита от повторной обработки одного и того же Hit ID (§94)
	if not _mark_hit_id_processed(req.hit_id):
		res.outcome = PFHitResult.HitOutcome.REJECTED
		res.failure_reason = "duplicate_hit_id"
		return res

	# 2. Проверка валидности цели и активности атаки (если не независимый снаряд!)
	if req.target_entity == null or not is_instance_valid(req.target_entity):
		res.outcome = PFHitResult.HitOutcome.INVALID_TARGET
		res.failure_reason = "target_invalid_or_freed"
		return res
	if not req.is_projectile and req.attack_instance != null and req.attack_instance.is_terminated():
		res.outcome = PFHitResult.HitOutcome.CANCELLED
		res.failure_reason = "attack_already_terminated"
		return res

	var src_asc: PFAbilitySystemComponent = req.source_asc as PFAbilitySystemComponent if (req.source_asc != null and is_instance_valid(req.source_asc)) else null
	var tgt_asc: PFAbilitySystemComponent = req.target_asc as PFAbilitySystemComponent if (req.target_asc != null and is_instance_valid(req.target_asc)) else null
	var src_combat: Node = req.source_combat if (req.source_combat != null and is_instance_valid(req.source_combat)) else null
	var tgt_combat: Node = req.target_combat if (req.target_combat != null and is_instance_valid(req.target_combat)) else null

	# 3. Валидация Hit Registry (§17)
	if req.hit_registry != null:
		var reg_chk: Dictionary = req.hit_registry.can_hit(
			req.target_entity_id,
			req.event_time,
			req.window_id,
			req.hit_group,
			res.hurtbox_id
		)
		if not bool(reg_chk["allowed"]):
			res.outcome = PFHitResult.HitOutcome.ALREADY_HIT
			res.failure_reason = String(reg_chk["reason"])
			_emit_combat_event(src_asc, "event.combat.hit.rejected", 0.0, res.to_dict(), req.combat_context)
			return res

	# Событие геометрического обнаружения столкновения (ДО принятия/защиты! §29)
	_emit_combat_event(src_asc, "event.combat.hit.detected", 0.0, res.to_dict(), req.combat_context)
	if not is_instance_valid(req.target_entity):
		res.outcome = PFHitResult.HitOutcome.INVALID_TARGET
		res.failure_reason = "target_freed_in_detected"
		return res
	if not req.is_projectile and req.attack_instance != null and req.attack_instance.is_terminated():
		res.outcome = PFHitResult.HitOutcome.CANCELLED
		res.failure_reason = "attack_cancelled_in_detected"
		return res

	# 4. Defense Resolution (Dodge -> Immune -> Parry -> Block / Guard Break)
	var def_res: Dictionary = {
		"outcome": PFHitResult.HitOutcome.HIT,
		"damage_scale": 1.0,
		"poise_scale": 1.0,
		"knockback_scale": 1.0,
		"guard_broken": false,
		"perfect_parry": false,
		"perfect_dodge": false,
		"guard_delta": 0.0,
		"reason": "",
	}
	if tgt_combat != null and tgt_combat.has_method("evaluate_incoming_defense"):
		def_res = tgt_combat.call("evaluate_incoming_defense", req) as Dictionary
	elif tgt_asc != null and tgt_asc.has_tag("state.invulnerable"):
		def_res["outcome"] = PFHitResult.HitOutcome.IMMUNE
		def_res["damage_scale"] = 0.0
		def_res["poise_scale"] = 0.0
		def_res["reason"] = "state_invulnerable"

	var outcome: PFHitResult.HitOutcome = int(def_res["outcome"]) as PFHitResult.HitOutcome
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

	# 5. Регистрируем столкновение в Hit Registry согласно политике расходования при защите!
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
	if req.hit_registry != null:
		req.hit_registry.record_collision(
			req.target_entity_id,
			req.event_time,
			consume_hit,
			req.window_id,
			req.hit_group,
			res.hurtbox_id,
			res.get_outcome_name()
		)

	var dp: PFDamageProfile = req.damage_profile
	var dmg_scale: float = float(def_res.get("damage_scale", 1.0))
	var poise_scale: float = float(def_res.get("poise_scale", 1.0))
	var kb_scale: float = float(def_res.get("knockback_scale", 1.0))

	# 6. Расчёт урона по компонентам + транзакционное применение в GAS (если не Dodge / Parry / Immune)
	var was_alive_before: bool = (tgt_asc == null) or (not tgt_asc.has_tag("state.dead") and tgt_asc.get_attribute_value("health", 1.0) > 0.0001)
	if dp != null:
		res.poise_damage = dp.poise_damage * req.poise_scale * poise_scale * (req.hurtbox.poise_multiplier if req.hurtbox != null else 1.0)
		res.guard_damage = dp.guard_damage * (req.hurtbox.guard_multiplier if req.hurtbox != null else 1.0)
		_calculate_and_apply_damage(req, res, dp, src_asc, tgt_asc, dmg_scale)

	# Проверяем смерть цели
	if was_alive_before and tgt_asc != null and is_instance_valid(tgt_asc):
		if tgt_asc.has_tag("state.dead") or (tgt_asc.has_attribute("health") and tgt_asc.get_attribute_value("health") <= 0.0001):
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

	# 8. Реакция цели (Hit Reaction / Stagger / Knockback) или прерывание атакующего при Parry!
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

	# 10. Единые боевые Gameplay Events (§29 — без дублирования!)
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

	# 11. Уведомляем Combat Components для Cues, Hit Stop и истории (презентация полностью изолирована от логики!)
	if src_combat != null and is_instance_valid(src_combat) and src_combat.has_method("_on_resolved_hit_as_attacker"):
		src_combat.call("_on_resolved_hit_as_attacker", res, req)
	if tgt_combat != null and is_instance_valid(tgt_combat) and tgt_combat.has_method("_on_resolved_hit_as_defender"):
		tgt_combat.call("_on_resolved_hit_as_defender", res, req)

	return res


static func _calculate_and_apply_damage(
	req: PFHitRequest,
	res: PFHitResult,
	dp: PFDamageProfile,
	src_asc: PFAbilitySystemComponent,
	tgt_asc: PFAbilitySystemComponent,
	defense_dmg_scale: float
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

	# Пользовательская формула урона (§30)
	if dp.custom_calculator.is_valid():
		var custom_out: Variant = dp.custom_calculator.call(dp, req, src_asc, tgt_asc, rng)
		if custom_out is Dictionary and not (custom_out as Dictionary).is_empty():
			var cd: Dictionary = custom_out as Dictionary
			res.requested_damage = float(cd.get("requested_damage", dp.base_damage))
			res.calculated_damage = float(cd.get("calculated_damage", res.requested_damage))
			res.critical_hit = bool(cd.get("critical_hit", false))
			_apply_final_damage_to_gas(tgt_asc, dp, res, res.calculated_damage)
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
			var cm: float = _read_attr(src_asc, req.captured_source_attributes, dp.crit_multiplier_attribute, dp.default_crit_multiplier)
			crit_mult = cm if cm > 0.001 else dp.default_crit_multiplier
	res.critical_hit = is_crit

	# Проходим по всем компонентам урона (§31: например Physical 30 + Fire 15!)
	var components: Array[Dictionary] = dp.get_all_components()
	var total_requested: float = 0.0
	var total_calculated: float = 0.0
	var total_mitigated: float = 0.0
	var total_blocked: float = 0.0
	var total_prevented: float = 0.0
	var dtypes := PackedStringArray()

	for comp in components:
		var dt_tag: String = String(comp.get("damage_type", "damage.physical"))
		if not dtypes.has(dt_tag):
			dtypes.append(dt_tag)

		var raw: float = float(comp.get("base_damage", 0.0))
		var src_attr: String = String(comp.get("source_scaling_attribute", ""))
		var src_fac: float = float(comp.get("source_scaling_factor", 0.0))
		if src_attr != "" and absf(src_fac) > 0.00001:
			raw += _read_attr(src_asc, req.captured_source_attributes, src_attr, 0.0) * src_fac
		var tgt_attr: String = String(comp.get("target_scaling_attribute", ""))
		var tgt_fac: float = float(comp.get("target_scaling_factor", 0.0))
		if tgt_attr != "" and absf(tgt_fac) > 0.00001 and tgt_asc != null:
			raw += tgt_asc.get_attribute_value(tgt_attr, 0.0) * tgt_fac

		raw *= maxf(0.0, req.damage_scale)
		if is_crit:
			raw *= crit_mult
		# Weak Point / Body Region multiplier (§16)
		var region_mul: float = req.hurtbox.get_damage_multiplier_for_type(dt_tag) if req.hurtbox != null else 1.0
		var pre_def: float = raw * region_mul
		total_requested += pre_def

		# Проверка иммунитета конкретного компонента или полной защиты (Dodge / Parry / Immune)
		var comp_immune: bool = res.immune or res.dodged or res.parried or (req.hurtbox != null and req.hurtbox.is_immune_to_damage_type(dt_tag))
		if comp_immune:
			total_prevented += pre_def
			res.damage_breakdown.append({
				"damage_type": dt_tag, "requested": pre_def, "calculated": 0.0, "mitigated": 0.0, "prevented": pre_def, "immune": true
			})
			continue

		# Defense Resolution (Block reduction)
		var after_def: float = pre_def * clampf(defense_dmg_scale, 0.0, 1.0)
		var blk_amt: float = maxf(0.0, pre_def - after_def)
		total_blocked += blk_amt

		# Armor & Resistance (§32: пропускаются для damage.true; физическая броня применяется к damage.physical*, если не указано иначе!)
		var after_armor: float = after_def
		var is_true: bool = dp.ignore_armor_for_true_damage and dp.is_true_damage_type(dt_tag)
		var comp_uses_armor: bool = bool(comp.get("use_armor", PFGameplayTagContainer.tag_matches_hierarchy(dt_tag, "damage.physical")))
		if not is_true and tgt_asc != null:
			if comp_uses_armor and dp.armor_model != PFDamageProfile.ArmorModel.NONE and dp.armor_attribute != "" and tgt_asc.has_attribute(dp.armor_attribute):
				var raw_armor: float = maxf(0.0, tgt_asc.get_attribute_value(dp.armor_attribute, 0.0))
				var pen_pct: float = clampf(float(comp.get("armor_penetration_percent", dp.armor_penetration_percent)), 0.0, 1.0)
				var pen_flat: float = maxf(0.0, float(comp.get("armor_penetration_flat", dp.armor_penetration_flat)))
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
				var res_val: float = tgt_asc.get_attribute_value(res_attr, 0.0)
				var res_pen: float = clampf(float(comp.get("resistance_penetration", dp.resistance_penetration)), 0.0, 1.0)
				var eff_res: float = clampf(res_val - res_pen, -1.0, 0.95)
				after_armor *= (1.0 - eff_res)

		if not dp.allow_negative_damage_as_heal:
			after_armor = clampf(after_armor, dp.min_damage, dp.max_damage)
		var mit_amt: float = maxf(0.0, after_def - after_armor)
		total_mitigated += mit_amt
		total_calculated += after_armor
		res.damage_breakdown.append({
			"damage_type": dt_tag,
			"requested": pre_def,
			"calculated": after_armor,
			"mitigated": mit_amt,
			"blocked": blk_amt,
			"immune": false,
		})

	res.damage_types = dtypes
	res.requested_damage = total_requested
	res.calculated_damage = total_calculated
	res.mitigated_damage = total_mitigated
	res.blocked_damage = total_blocked
	res.prevented_damage = total_prevented + total_mitigated + total_blocked

	if total_calculated > 0.00001 and not res.immune and not res.dodged and not res.parried:
		_apply_final_damage_to_gas(tgt_asc, dp, res, total_calculated)


static func _apply_final_damage_to_gas(
	tgt_asc: PFAbilitySystemComponent,
	dp: PFDamageProfile,
	res: PFHitResult,
	final_dmg: float
) -> void:
	if tgt_asc == null or not is_instance_valid(tgt_asc) or final_dmg <= 0.00001:
		return
	# Атомарное транзакционное применение Shield + Health в PFAttributeSet (без двойных уведомлений!)
	tgt_asc._begin_transaction()
	var remaining: float = final_dmg
	var actual_sh_delta: float = 0.0
	if dp.absorb_with_shield and tgt_asc.has_attribute("shield"):
		var sh_val: float = tgt_asc.get_attribute_value("shield", 0.0)
		if sh_val > 0.0001:
			var want_sh: float = minf(sh_val, remaining * dp.shield_damage_multiplier)
			var after_sh: float = tgt_asc.modify_attribute_base_value("shield", -want_sh, dp.profile_id)
			actual_sh_delta = after_sh - sh_val
			var act_sh_dmg: float = maxf(0.0, -actual_sh_delta)
			var absorbed_from_pool: float = act_sh_dmg / maxf(0.01, dp.shield_damage_multiplier)
			remaining = maxf(0.0, remaining - absorbed_from_pool)
			res.actual_shield_delta = actual_sh_delta
			res.actual_shield_damage = act_sh_dmg
			res.shield_absorbed = act_sh_dmg

	var actual_hp_delta: float = 0.0
	if remaining > 0.00001 and tgt_asc.has_attribute("health"):
		var hp_before: float = tgt_asc.get_attribute_value("health", 0.0)
		var hp_after: float = tgt_asc.modify_attribute_base_value("health", -remaining, dp.profile_id)
		actual_hp_delta = hp_after - hp_before
		var act_hp_dmg: float = maxf(0.0, -actual_hp_delta)
		res.actual_health_delta = actual_hp_delta
		res.actual_health_damage = act_hp_dmg
		res.overkill = maxf(0.0, remaining - act_hp_dmg)

	res.actual_total_damage = res.actual_health_damage + res.actual_shield_damage
	tgt_asc._end_transaction()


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
