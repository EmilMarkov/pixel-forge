@tool
class_name PFHitReactionController
extends RefCounted
## Контроллер Poise, Stagger, Super/Hyper Armor и Hit Reactions (Pixel Forge v5.1, §§40-45).
##
## - Повреждение Poise использует существующие Attributes GAS (`poise`, `max_poise`, `stagger_resistance`, `knockback_resistance`);
## - Super Armor / Hyper Armor проверяются через GAS теги (`state.super_armor`, `state.hyper_armor`);
## - Смерть (`Death`) имеет наивысший приоритет и всегда обрабатывается корректно;
## - Прерывание старой реакции новой гарантированно очищает старые теги, Movement Actions и Animation Overrides!

var profiles: Array[PFHitReactionProfile] = []
var asc: PFAbilitySystemComponent = null
var anim_adapter: PFCombatAnimationAdapter = null
var movement_adapter: PFCombatMovementAdapter = null
var owner_actor: Node = null
var top_down_mode: bool = false

var active_reaction: PFHitReactionProfile = null
var active_reaction_remaining: float = 0.0
var active_reaction_owner_id: int = 0
var active_reaction_owner_token: String = ""
var _reaction_tag_handles: Array[int] = []
var _reaction_anim_instance_id: int = 0
var _poise_regen_delay_remaining: float = 0.0
var poise_regen_delay_sec: float = 1.6
var poise_regen_per_sec: float = 12.0


func install_default_profiles() -> void:
	if not profiles.is_empty():
		return
	var p_death := PFHitReactionProfile.make("death", PFHitReactionProfile.ReactionType.DEATH, 100, 1.0, "death", Vector2(70.0, -24.0))
	p_death.require_death = true
	p_death.granted_tags = PackedStringArray(["state.dead"])

	var p_gb := PFHitReactionProfile.make("guard_break", PFHitReactionProfile.ReactionType.GUARD_BREAK, 80, 0.85, "stagger", Vector2(120.0, -16.0))
	p_gb.require_guard_broken = true
	p_gb.granted_tags = PackedStringArray(["state.guard_broken", "state.staggered"])

	var p_stagger := PFHitReactionProfile.make("stagger", PFHitReactionProfile.ReactionType.STAGGER, 50, 0.45, "stagger", Vector2(110.0, -20.0))
	p_stagger.require_poise_broken = true
	p_stagger.granted_tags = PackedStringArray(["state.staggered"])

	var p_heavy := PFHitReactionProfile.make("heavy_flinch", PFHitReactionProfile.ReactionType.HEAVY_FLINCH, 30, 0.28, "hurt", Vector2(95.0, -18.0))
	p_heavy.min_poise_damage = 18.0
	p_heavy.granted_tags = PackedStringArray(["state.flinching"])

	var p_light := PFHitReactionProfile.make("light_flinch", PFHitReactionProfile.ReactionType.LIGHT_FLINCH, 10, 0.16, "hurt", Vector2(65.0, -10.0))
	p_light.granted_tags = PackedStringArray(["state.flinching"])

	profiles = [p_death, p_gb, p_stagger, p_heavy, p_light]


func step(dt: float) -> void:
	if dt <= 0.0:
		return
	if active_reaction != null and active_reaction.reaction_type != PFHitReactionProfile.ReactionType.DEATH:
		active_reaction_remaining = maxf(0.0, active_reaction_remaining - dt)
		if active_reaction_remaining <= 0.00001:
			clear_active_reaction("reaction_completed")

	# Восстановление Poise после задержки (через GAS атрибут `poise`!)
	if asc != null and is_instance_valid(asc) and asc.has_attribute("poise") and not asc.has_tag("state.dead"):
		if _poise_regen_delay_remaining > 0.0:
			_poise_regen_delay_remaining = maxf(0.0, _poise_regen_delay_remaining - dt)
		else:
			var cur_p: float = asc.get_attribute_value("poise")
			var max_p: float = asc.attributes.get_effective_max_value("poise")
			if cur_p < max_p - 0.01:
				var rate: float = asc.get_attribute_value("poise_recovery", poise_regen_per_sec) if asc.has_attribute("poise_recovery") else poise_regen_per_sec
				asc.modify_attribute_base_value("poise", rate * dt, "poise_recovery")


func clear_active_reaction(reason: String = "cleared") -> void:
	if active_reaction == null and _reaction_tag_handles.is_empty():
		return
	if asc != null and is_instance_valid(asc) and not _reaction_tag_handles.is_empty():
		asc.tags.remove_tag_handles(_reaction_tag_handles)
	_reaction_tag_handles.clear()
	if movement_adapter != null and active_reaction_owner_token != "":
		movement_adapter.cancel_for_owner(active_reaction_owner_token)
	if anim_adapter != null and active_reaction_owner_token != "":
		anim_adapter.pop_pose_override(active_reaction_owner_token)
	if _reaction_anim_instance_id > 0 and asc != null and is_instance_valid(asc):
		var ad := asc.get_animation_adapter()
		if ad != null and ad.has_method("interrupt_instance"):
			ad.interrupt_instance(_reaction_anim_instance_id, "override", "suppress_pending")
	_reaction_anim_instance_id = 0
	active_reaction = null
	active_reaction_remaining = 0.0
	active_reaction_owner_id = 0
	active_reaction_owner_token = ""
	var _unused: String = reason


## Разделяет Direction To Source, Attack Direction, Contact Normal и Knockback Direction (§44).
## В Top-Down режиме (is_top_down = true) используется честный 2D-скаляр без фиктивных top/bottom гравитации!
static func classify_relative_direction(defender_facing: Vector2, attack_dir: Vector2, is_top_down: bool = false) -> String:
	var face: Vector2 = defender_facing.normalized() if defender_facing.length() > 0.001 else Vector2.RIGHT
	var adir: Vector2 = attack_dir.normalized() if attack_dir.length() > 0.001 else Vector2.RIGHT
	if not is_top_down and absf(adir.y) > absf(adir.x) * 1.35:
		return "top" if adir.y > 0.0 else "bottom"
	# Если удар летит навстречу лицу защитника (dot <= 0) — это удар спереди!
	if face.dot(adir) <= 0.0:
		return "front"
	return "back"


## Применяет Poise Damage и выбирает/исполняет подходящую реакцию, заполняя поля PFHitResult!
func apply_hit_reaction(
	res: PFHitResult,
	req: PFHitRequest,
	target_combat: Node,
	defender_facing: Vector2
) -> PFHitReactionProfile:
	if profiles.is_empty():
		install_default_profiles()

	var dp: PFDamageProfile = req.damage_profile
	var poise_broken: bool = false

	# 1. Применяем Poise Damage (если PFHitResolver ещё не применил его в единой GAS-транзакции §44!)
	if asc != null and is_instance_valid(asc) and res.poise_damage > 0.0001:
		var stag_res: float = clampf(asc.get_attribute_value("stagger_resistance", 0.0), 0.0, 0.95) if asc.has_attribute("stagger_resistance") else 0.0
		var eff_poise_dmg: float = res.poise_damage * (1.0 - stag_res)
		if asc.has_attribute("poise"):
			if absf(res.actual_poise_delta) <= 0.00001:
				var p_before: float = asc.get_attribute_value("poise")
				var p_after: float = asc.modify_attribute_base_value("poise", -eff_poise_dmg, "combat_poise_dmg")
				res.actual_poise_delta = p_after - p_before
			_poise_regen_delay_remaining = poise_regen_delay_sec
			if asc.get_attribute_value("poise") <= asc.attributes.get_effective_min_value("poise") + 0.0001:
				poise_broken = true
		else:
			poise_broken = eff_poise_dmg >= 25.0

	# 2. Проверка Super Armor / Hyper Armor через GAS-теги (§42)
	var has_super_armor: bool = asc != null and is_instance_valid(asc) and asc.has_tag("state.super_armor") and (dp == null or not dp.breaks_super_armor)
	var has_hyper_armor: bool = asc != null and is_instance_valid(asc) and asc.has_tag("state.hyper_armor") and (dp == null or not dp.breaks_hyper_armor)

	# 3. Выбираем наиболее приоритетный подходящий профиль реакции
	var rel_dir: String = classify_relative_direction(defender_facing, res.attack_direction, top_down_mode)
	var chosen: PFHitReactionProfile = null
	for p in profiles:
		if p == null:
			continue
		if not p.matches_hit(res, asc, poise_broken, rel_dir):
			continue
		# Super Armor блокирует LIGHT_FLINCH / HEAVY_FLINCH; Hyper Armor блокирует также STAGGER (но НЕ Death и НЕ Guard Break!)
		if p.reaction_type != PFHitReactionProfile.ReactionType.DEATH and p.reaction_type != PFHitReactionProfile.ReactionType.GUARD_BREAK:
			if has_super_armor and (p.reaction_type == PFHitReactionProfile.ReactionType.LIGHT_FLINCH or p.reaction_type == PFHitReactionProfile.ReactionType.HEAVY_FLINCH):
				continue
			if has_hyper_armor and (p.reaction_type == PFHitReactionProfile.ReactionType.LIGHT_FLINCH or p.reaction_type == PFHitReactionProfile.ReactionType.HEAVY_FLINCH or p.reaction_type == PFHitReactionProfile.ReactionType.STAGGER):
				continue
		if chosen == null or p.priority > chosen.priority:
			chosen = p

	if chosen == null:
		return null

	# 4. Прерываем старую реакцию с полной очисткой тегов/движения/override'ов (§93)
	if active_reaction != null:
		if chosen.priority < active_reaction.priority and active_reaction.reaction_type == PFHitReactionProfile.ReactionType.DEATH:
			return active_reaction
		clear_active_reaction("replaced_by:" + chosen.reaction_id)

	active_reaction = chosen
	active_reaction_remaining = chosen.recovery_duration_sec
	active_reaction_owner_id = movement_adapter.allocate_owner_id() if movement_adapter != null else (res.hit_id + 100000)
	var actor_iid: int = owner_actor.get_instance_id() if (owner_actor != null and is_instance_valid(owner_actor)) else 0
	active_reaction_owner_token = PFCombatMovementAdapter.make_owner_token("reaction", active_reaction_owner_id, actor_iid, 1)

	res.reaction_type = chosen.get_type_name()
	res.staggered = (
		chosen.reaction_type == PFHitReactionProfile.ReactionType.STAGGER
		or chosen.reaction_type == PFHitReactionProfile.ReactionType.STUN
		or chosen.reaction_type == PFHitReactionProfile.ReactionType.GUARD_BREAK
		or chosen.reaction_type == PFHitReactionProfile.ReactionType.KNOCKDOWN
		or chosen.reaction_type == PFHitReactionProfile.ReactionType.LAUNCH
	)

	# 5. Выдаём теги реакции и прерываем активные атаки через GAS Cancellation API!
	if asc != null and is_instance_valid(asc):
		for gt in chosen.granted_tags:
			var th: int = asc.tags.add_tag_owned(String(gt), chosen.reaction_id, "hit_reaction", "reaction:%d" % active_reaction_owner_id)
			if th > 0:
				_reaction_tag_handles.append(th)
		if chosen.interrupts_active_attacks and not chosen.cancels_active_abilities_with_tags.is_empty():
			asc.cancel_abilities_with_tags(chosen.cancels_active_abilities_with_tags, "hit_reaction:" + chosen.reaction_id)
		for ge in chosen.gameplay_effects:
			if ge != null:
				var sp := asc.make_effect_spec(ge, req.combat_context.gameplay_context if req.combat_context != null else null)
				var er := asc.apply_effect_spec_to_self_ex(sp)
				var eh: int = int(er.get("active_effect_handle", 0))
				if eh > 0:
					res.applied_effect_handles.append(eh)

	# 6. Вычисляем Knockback и отправляем команду через узкий PFCombatMovementAdapter (§45)
	var kb_dir: Vector2 = res.attack_direction.normalized() if res.attack_direction.length() > 0.001 else Vector2.RIGHT
	var kb_mag_x: float = dp.knockback_strength if dp != null else chosen.movement_impulse.x
	var kb_mag_y: float = dp.knockback_vertical_launch if dp != null else chosen.movement_impulse.y
	var kb_vec: Vector2
	if top_down_mode:
		kb_vec = kb_dir * kb_mag_x
	else:
		kb_vec = Vector2(kb_dir.x * kb_mag_x, kb_mag_y if absf(kb_dir.y) < 0.5 else kb_dir.y * kb_mag_x)
	var kb_res: float = clampf(asc.get_attribute_value("knockback_resistance", 0.0), 0.0, 0.95) if (asc != null and asc.has_attribute("knockback_resistance")) else 0.0
	if movement_adapter != null and kb_vec.length() > 0.01:
		var applied_kb: Vector2 = movement_adapter.request_knockback(
			active_reaction_owner_token,
			kb_vec,
			chosen.impulse_duration_sec,
			chosen.impulse_deceleration,
			kb_res,
			40 if chosen.reaction_type == PFHitReactionProfile.ReactionType.DEATH else 30
		)
		res.knockback_vector = applied_kb
	else:
		res.knockback_vector = kb_vec * (1.0 - kb_res)

	# 7. Покадровая анимационная реакция через адаптер GAS (§43)
	if anim_adapter != null and chosen.animation_clip != "" and asc != null and is_instance_valid(asc):
		var ad := asc.get_animation_adapter()
		if ad != null and ad.get_adapter_kind() != "none":
			_reaction_anim_instance_id = ad.play_oneshot(chosen.animation_clip, chosen.animation_layer, 0.03, 1.0, "suppress_pending")

	if chosen.custom_handler.is_valid():
		chosen.custom_handler.call(chosen, res, target_combat)

	return chosen


func get_debug_dict() -> Dictionary:
	return {
		"active_reaction": active_reaction.reaction_id if active_reaction != null else "none",
		"reaction_type": active_reaction.get_type_name() if active_reaction != null else "NONE",
		"remaining": active_reaction_remaining,
		"poise_regen_delay": _poise_regen_delay_remaining,
	}
