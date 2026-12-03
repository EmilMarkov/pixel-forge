@tool
class_name PFCombatAbility
extends PFGameplayAbility
## Боевая способность поверх GAS: связывает PFAbilityInstance 1:1 с PFAttackInstance в PFCombatComponent (Pixel Forge v5.1, §§9-13).
##
## Гарантии:
## - Стоимость (Stamina/Mana) и Cooldown управляются СТРОГО через GAS (никаких дублирующих таймеров!);
## - Завершение или отмена PFAbilityInstance мгновенно закрывает PFAttackInstance, все окна и все Hitboxes;
## - Поддерживает TIME_DRIVEN, ANIMATION_EVENT_DRIVEN и HYBRID_DRIVEN источники времени окон.

@export var attack_definition: PFAttackDefinition = null
@export var commit_on_attack_release: bool = false ## Для заряжаемых атак: Commit происходит при отпускании заряда!


func _can_activate_custom(asc_node: Node, _context: PFGameplayContext, _target_data: PFTargetData2D) -> String:
	if attack_definition == null:
		return "PFCombatAbility '%s' has no attack_definition." % ability_id
	var owner_n: Node = asc_node.call("get_owner_actor") as Node if asc_node.has_method("get_owner_actor") else null
	var combat: Node = PFHurtbox2D.resolve_combat_for_node(owner_n)
	if combat == null:
		return "Owner has no PFCombatComponent."
	if attack_definition.require_airborne and asc_node.has_method("has_tag") and not bool(asc_node.call("has_tag", "state.airborne")):
		return "Attack requires airborne state."
	if not attack_definition.allow_airborne and asc_node.has_method("has_tag") and bool(asc_node.call("has_tag", "state.airborne")):
		return "Attack not allowed while airborne."
	return ""


func _on_activate(instance: RefCounted, asc_node: Node) -> void:
	var inst := instance as PFAbilityInstance
	var asc := asc_node as PFAbilitySystemComponent
	if inst == null or asc == null or attack_definition == null:
		return
	var context: PFGameplayContext = inst.context
	var owner_n: Node = asc.get_owner_actor()
	var combat: Node = PFHurtbox2D.resolve_combat_for_node(owner_n)
	if combat == null or not combat.has_method("_begin_attack_from_ability"):
		asc._finish_ability_instance(inst, PFAbilityInstance.State.FAILED, "missing_combat_component")
		return

	# Запускаем анимацию через стандартный GAS Animation Adapter (если задан клип и есть адаптер!)
	var anim_inst_id: int = 0
	var anim_supports_instance_id: bool = false
	var clip_to_play: String = attack_definition.charge_animation_clip if (attack_definition.is_chargeable and attack_definition.charge_animation_clip != "") else attack_definition.animation_clip
	if clip_to_play != "":
		var ad := asc.get_animation_adapter()
		if ad != null and ad.get_adapter_kind() != "none":
			anim_inst_id = ad.play_oneshot(
				clip_to_play,
				attack_definition.animation_layer,
				attack_definition.animation_fade_sec,
				attack_definition.animation_speed,
				animation_cancel_policy
			)
			if anim_inst_id > 0:
				anim_supports_instance_id = true
				inst.register_owned_animation(anim_inst_id, attack_definition.animation_layer, animation_cancel_policy)
			elif attack_definition.end_on_animation_complete and animation_required:
				asc._finish_ability_instance(inst, PFAbilityInstance.State.FAILED, "animation_start_failed")
				return
		elif combat.get("animation_adapter") != null:
			var cad: PFCombatAnimationAdapter = combat.get("animation_adapter") as PFCombatAnimationAdapter
			if cad != null and cad.get_backend_kind() == "animated_sprite":
				anim_inst_id = cad.play_animated_sprite_clip(clip_to_play, attack_definition.animation_speed)
				if anim_inst_id > 0:
					anim_supports_instance_id = true

	# Создаём и регистрируем изолированный PFAttackInstance (attack_instance_id привязывается к inst ДО событий! §26)
	var atk_inst: PFAttackInstance = combat.call("_begin_attack_from_ability", attack_definition, inst, context, anim_inst_id, anim_supports_instance_id) as PFAttackInstance
	if atk_inst == null:
		if inst.is_active():
			asc._finish_ability_instance(inst, PFAbilityInstance.State.FAILED, "attack_begin_failed")
		return
	# Безопасный повторный bind на случай внешнего переопределения
	if int(inst.get_runtime_var("attack_instance_id", 0)) <= 0:
		inst.set_runtime_var("attack_instance_id", atk_inst.attack_instance_id)


func _on_cancel(instance: RefCounted, asc_node: Node, reason: String) -> void:
	_terminate_linked_attack(instance, asc_node, PFAttackInstance.Phase.CANCELLED, reason)


func _on_end(instance: RefCounted, asc_node: Node, ended_normally: bool) -> void:
	var inst := instance as PFAbilityInstance
	var term_phase := PFAttackInstance.Phase.COMPLETED if ended_normally else PFAttackInstance.Phase.CANCELLED
	if inst != null:
		if inst.state == PFAbilityInstance.State.CANCELLED:
			term_phase = PFAttackInstance.Phase.CANCELLED
		elif inst.state == PFAbilityInstance.State.INTERRUPTED:
			term_phase = PFAttackInstance.Phase.INTERRUPTED
		elif inst.state == PFAbilityInstance.State.FAILED:
			term_phase = PFAttackInstance.Phase.FAILED
	_terminate_linked_attack(instance, asc_node, term_phase, inst.end_reason if inst != null else "ended")


func _terminate_linked_attack(instance: RefCounted, asc_node: Node, phase: PFAttackInstance.Phase, reason: String) -> void:
	var inst := instance as PFAbilityInstance
	var asc := asc_node as PFAbilitySystemComponent
	if inst == null or asc == null or not is_instance_valid(asc):
		return
	var atk_id: int = int(inst.get_runtime_var("attack_instance_id", 0))
	if atk_id <= 0:
		return
	var owner_n: Node = asc.get_owner_actor()
	var combat: Node = PFHurtbox2D.resolve_combat_for_node(owner_n)
	if combat != null and is_instance_valid(combat) and combat.has_method("_end_attack_instance"):
		combat.call("_end_attack_instance", atk_id, phase, reason)


static func make_for_attack(
	p_attack: PFAttackDefinition,
	p_costs: Dictionary = {"stamina": 12.0},
	p_cooldown_sec: float = 0.0,
	p_commit_policy: CommitPolicy = CommitPolicy.ON_ACTIVATION,
	p_refund_policy: RefundPolicy = RefundPolicy.NO_REFUND
) -> PFCombatAbility:
	var ab := PFCombatAbility.new()
	ab.attack_definition = p_attack
	ab.ability_id = p_attack.attack_id
	ab.display_name = p_attack.display_name
	ab.ability_tags = p_attack.attack_tags.duplicate()
	ab.blocked_tags = PackedStringArray(["state.dead", "state.stunned", "state.guard_broken"])
	ab.granted_tags_while_active = PackedStringArray(["state.attacking"])
	ab.costs = p_costs.duplicate(true)
	ab.cooldown_sec = p_cooldown_sec
	if p_cooldown_sec > 0.0001:
		ab.cooldown_tags = PackedStringArray(["cooldown." + p_attack.attack_id])
	ab.commit_policy = p_commit_policy
	ab.refund_policy = p_refund_policy
	ab.retrigger_policy = RetriggerPolicy.ALLOW_PARALLEL
	ab.duration_sec = 0.0 # Длительностью управляет PFAttackInstance (фазы + окна + зарядка)!
	return ab
