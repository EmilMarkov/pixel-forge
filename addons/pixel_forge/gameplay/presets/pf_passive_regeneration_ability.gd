@tool
class_name PFPassiveRegenerationAbility
extends PFGameplayAbility
## Стандартная пассивная способность регенерации (Pixel Forge v5.0, §48.8).
##
## Демонстрирует:
## - Автоматическую активацию при выдаче (`PASSIVE_ON_GRANTED`);
## - Периодическое восстановление выносливости и здоровья без привязки к анимации;
## - Реакцию на игровое событие `event.damage.received`: ставит регенерацию на паузу
##   на `damage_pause_sec` секунд через временный тег `status.regen_paused`.

@export_range(0.0, 200.0, 1.0) var stamina_per_sec: float = 16.0
@export_range(0.0, 200.0, 0.5) var health_per_sec: float = 2.0
@export_range(0.05, 5.0, 0.05) var tick_period_sec: float = 0.25
@export_range(0.0, 30.0, 0.1) var damage_pause_sec: float = 2.0


func _init() -> void:
	ability_id = "passive_regeneration"
	display_name = "Passive Regeneration"
	description = "Periodically restores Stamina and Health; pauses briefly after taking damage."
	activation_policy = ActivationPolicy.PASSIVE_ON_GRANTED
	retrigger_policy = RetriggerPolicy.REJECT_WHILE_ACTIVE
	ability_tags = PackedStringArray(["ability.passive.regen"])
	granted_tags_while_active = PackedStringArray(["status.regenerating"])


func _on_activate(instance: RefCounted, asc: Node) -> void:
	var regen_eff := PFGameplayEffect.new()
	regen_eff.effect_id = "ge_passive_regen_tick"
	regen_eff.display_name = "Passive Regeneration Tick"
	regen_eff.duration_policy = PFGameplayEffect.DurationPolicy.INFINITE
	regen_eff.period_sec = maxf(0.05, tick_period_sec)
	regen_eff.execute_periodic_on_apply = false
	regen_eff.ongoing_blocked_tags = PackedStringArray(["status.regen_paused", "state.dead"])
	regen_eff.asset_tags = PackedStringArray(["status.regenerating"])

	if stamina_per_sec > 0.001:
		regen_eff.modifiers.append(PFAttributeModifier.make("stamina", PFAttributeModifier.Operation.ADD, stamina_per_sec * tick_period_sec))
	if health_per_sec > 0.001:
		regen_eff.modifiers.append(PFAttributeModifier.make("health", PFAttributeModifier.Operation.ADD, health_per_sec * tick_period_sec))

	var sp: PFGameplayEffectSpec = asc.call("make_effect_spec", regen_eff, instance.get("context")) as PFGameplayEffectSpec
	sp.owner_ability_activation_id = int(instance.get("activation_id"))
	sp.bound_to_ability_lifetime = true
	var h: int = int(asc.call("apply_effect_spec_to_self", sp))
	if h > 0:
		instance.call("register_owned_effect", h, asc)


func _on_event(instance: RefCounted, asc: Node, event: PFGameplayEvent) -> void:
	if event == null or damage_pause_sec <= 0.001:
		return
	if event.matches_tag("event.damage.received", false) and event.magnitude > 0.0001:
		var pause_eff := PFGameplayEffect.new()
		pause_eff.effect_id = "ge_regen_pause"
		pause_eff.display_name = "Regeneration Paused"
		pause_eff.duration_policy = PFGameplayEffect.DurationPolicy.DURATION
		pause_eff.duration_sec = damage_pause_sec
		pause_eff.granted_tags = PackedStringArray(["status.regen_paused"])
		pause_eff.asset_tags = PackedStringArray(["status.regen_paused"])
		pause_eff.stacking_policy = PFGameplayEffect.StackingPolicy.REFRESH_DURATION
		var sp: PFGameplayEffectSpec = asc.call("make_effect_spec", pause_eff, instance.get("context")) as PFGameplayEffectSpec
		asc.call("apply_effect_spec_to_self", sp)
