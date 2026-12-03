@tool
class_name PFEffectExecution
extends Resource
## Расширяемый расчётный блок Gameplay Effect (Pixel Forge v5.0).
##
## Позволяет настраивать игровые формулы урона, лечения, поглощения щитом, критических ударов,
## элементальных взаимодействий (например, Wet + Electric) как ресурсами в Инспекторе,
## так и пользовательскими GDScript-подклассами (переопределение `_compute_custom`),
## не зашивая жёсткую RPG-формулу в ядро GAS.

enum ExecutionMode {
	SIMPLE_DELTA = 0,
	DAMAGE_FORMULA = 1,
	HEAL_FORMULA = 2,
	CUSTOM_ONLY = 3,
}

@export var execution_name: String = ""
@export var mode: ExecutionMode = ExecutionMode.SIMPLE_DELTA
@export var target_attribute: String = "health"
@export var base_magnitude: float = 0.0
@export var set_by_caller_key: String = ""
@export var scale_by_stacks: bool = true

@export_group("Attribute Scaling & Mitigation")
@export var source_scaling_attribute: String = ""
@export var source_scaling_factor: float = 0.0
@export var defense_attribute: String = "defense"
@export var defense_factor: float = 0.0
@export var shield_attribute: String = "shield"
@export var absorb_with_shield: bool = false
@export var min_final_amount: float = 0.0

@export_group("Critical Hits (Seeded RNG)")
@export var allow_crit: bool = false
@export var crit_chance_attribute: String = "crit_chance"
@export var crit_multiplier_attribute: String = "crit_multiplier"
@export var default_crit_multiplier: float = 1.5

@export_group("Tag Synergy / Elemental Rules")
@export var damage_type_tag: String = ""
## Если у цели есть этот тег (например `status.wet`), применяется множитель и опциональный бонусный эффект.
@export var bonus_if_target_has_tag: String = ""
@export var bonus_tag_multiplier: float = 1.0
@export var bonus_tag_extra_effect: Resource = null

@export_group("Gameplay Events")
@export var emit_target_event_tag: String = ""
@export var emit_source_event_tag: String = ""
@export var respect_invulnerable_tag: String = "state.invulnerable"


func execute(
	spec: RefCounted,
	source_asc: Node,
	target_asc: Node,
	stack_count: int = 1,
	rng: RandomNumberGenerator = null
) -> Array[Dictionary]:
	if mode == ExecutionMode.CUSTOM_ONLY:
		return _compute_custom(spec, source_asc, target_asc, stack_count, rng)

	var stacks_mul: float = float(maxi(1, stack_count)) if scale_by_stacks else 1.0
	var mag: float = base_magnitude
	if set_by_caller_key != "" and spec != null and spec.has_method("has_magnitude") and bool(spec.call("has_magnitude", set_by_caller_key)):
		mag = float(spec.call("get_magnitude", set_by_caller_key, base_magnitude))

	var src_bonus: float = 0.0
	if source_scaling_attribute != "" and absf(source_scaling_factor) > 0.00001:
		var src_val: float = _read_attr_from_spec_or_asc(spec, source_asc, source_scaling_attribute, true)
		src_bonus = src_val * source_scaling_factor

	var raw_amount: float = (mag + src_bonus) * stacks_mul
	if is_nan(raw_amount) or is_inf(raw_amount):
		return []

	var bonus_triggered: bool = false
	if bonus_if_target_has_tag != "" and target_asc != null and target_asc.has_method("has_tag"):
		if bool(target_asc.call("has_tag", bonus_if_target_has_tag)):
			bonus_triggered = true
			raw_amount *= bonus_tag_multiplier

	var is_crit: bool = false
	if allow_crit and mode == ExecutionMode.DAMAGE_FORMULA and raw_amount > 0.0:
		var cc: float = clampf(_read_attr_from_spec_or_asc(spec, source_asc, crit_chance_attribute, true), 0.0, 1.0)
		if cc > 0.0001:
			var roll: float = rng.randf() if rng != null else randf()
			if roll < cc:
				is_crit = true
				var cm: float = _read_attr_from_spec_or_asc(spec, source_asc, crit_multiplier_attribute, true)
				if cm <= 0.0001:
					cm = default_crit_multiplier
				raw_amount *= cm

	var src_actor_name: String = ""
	if source_asc != null and is_instance_valid(source_asc) and source_asc.has_method("get_owner_actor"):
		var sn: Node = source_asc.call("get_owner_actor") as Node
		if sn != null:
			src_actor_name = sn.name
	var tgt_actor_name: String = ""
	if target_asc != null and is_instance_valid(target_asc) and target_asc.has_method("get_owner_actor"):
		var tn: Node = target_asc.call("get_owner_actor") as Node
		if tn != null:
			tgt_actor_name = tn.name

	var results: Array[Dictionary] = []

	match mode:
		ExecutionMode.SIMPLE_DELTA:
			results.append({
				"attribute_id": target_attribute,
				"delta": raw_amount,
				"requested_damage": absf(raw_amount),
				"calculated_damage": absf(raw_amount),
				"actual_health_delta": 0.0,
				"shield_absorbed": 0.0,
				"was_immune": false,
				"was_blocked": false,
				"is_crit": is_crit,
				"bonus_triggered": bonus_triggered,
				"damage_type": damage_type_tag,
				"source_name": src_actor_name,
				"target_name": tgt_actor_name,
				"failure_reason": "",
				"target_event_tag": emit_target_event_tag,
				"source_event_tag": emit_source_event_tag,
				"extra_effect": bonus_tag_extra_effect if bonus_triggered else null,
			})

		ExecutionMode.HEAL_FORMULA:
			var heal_amt: float = maxf(min_final_amount, raw_amount)
			results.append({
				"attribute_id": target_attribute,
				"delta": heal_amt,
				"requested_damage": 0.0,
				"calculated_damage": 0.0,
				"requested_heal": raw_amount,
				"calculated_heal": heal_amt,
				"actual_health_delta": 0.0,
				"shield_absorbed": 0.0,
				"was_immune": false,
				"was_blocked": false,
				"is_crit": is_crit,
				"bonus_triggered": bonus_triggered,
				"damage_type": damage_type_tag,
				"source_name": src_actor_name,
				"target_name": tgt_actor_name,
				"failure_reason": "",
				"target_event_tag": emit_target_event_tag,
				"source_event_tag": emit_source_event_tag,
				"extra_effect": bonus_tag_extra_effect if bonus_triggered else null,
			})

		ExecutionMode.DAMAGE_FORMULA:
			if respect_invulnerable_tag != "" and target_asc != null and target_asc.has_method("has_tag"):
				if bool(target_asc.call("has_tag", respect_invulnerable_tag)):
					results.append({
						"attribute_id": target_attribute,
						"delta": 0.0,
						"requested_damage": raw_amount,
						"calculated_damage": 0.0,
						"mitigated_damage": 0.0,
						"absorbed_damage": 0.0,
						"blocked_damage": 0.0,
						"prevented_damage": raw_amount,
						"total_damage": 0.0,
						"health_damage": 0.0,
						"actual_health_delta": 0.0,
						"actual_health_damage": 0.0,
						"actual_shield_delta": 0.0,
						"actual_shield_damage": 0.0,
						"actual_total_damage": 0.0,
						"overkill": 0.0,
						"shield_absorbed": 0.0,
						"absorbed_by_shield": 0.0,
						"was_immune": true,
						"was_blocked": false,
						"is_crit": false,
						"bonus_triggered": bonus_triggered,
						"damage_type": damage_type_tag,
						"source_name": src_actor_name,
						"target_name": tgt_actor_name,
						"failure_reason": "target_invulnerable",
						"target_event_tag": "",
						"source_event_tag": "",
						"extra_effect": null,
					})
					return results
			var def_val: float = 0.0
			if defense_attribute != "" and absf(defense_factor) > 0.00001:
				def_val = _read_attr_from_spec_or_asc(spec, target_asc, defense_attribute, false) * defense_factor
			var final_dmg: float = maxf(min_final_amount, raw_amount - def_val)
			var mitigated_dmg: float = maxf(0.0, raw_amount - final_dmg)
			var remaining_dmg: float = final_dmg
			var absorbed: float = 0.0

			if absorb_with_shield and shield_attribute != "" and target_asc != null and target_asc.has_method("has_attribute"):
				if bool(target_asc.call("has_attribute", shield_attribute)):
					var shield_val: float = float(target_asc.call("get_attribute_value", shield_attribute, 0.0))
					if shield_val > 0.0001 and remaining_dmg > 0.0:
						absorbed = minf(shield_val, remaining_dmg)
						remaining_dmg -= absorbed
						results.append({
							"attribute_id": shield_attribute,
							"delta": -absorbed,
							"requested_damage": raw_amount,
							"calculated_damage": final_dmg,
							"mitigated_damage": mitigated_dmg,
							"absorbed_damage": absorbed,
							"blocked_damage": 0.0,
							"prevented_damage": mitigated_dmg,
							"actual_health_delta": 0.0,
							"actual_health_damage": 0.0,
							"actual_shield_delta": 0.0,
							"actual_shield_damage": 0.0,
							"actual_total_damage": 0.0,
							"overkill": 0.0,
							"shield_absorbed": absorbed,
							"absorbed_by_shield": absorbed,
							"was_immune": false,
							"was_blocked": false,
							"is_crit": is_crit,
							"bonus_triggered": bonus_triggered,
							"damage_type": damage_type_tag,
							"source_name": src_actor_name,
							"target_name": tgt_actor_name,
							"failure_reason": "",
							"target_event_tag": "",
							"source_event_tag": "",
							"extra_effect": null,
						})

			var t_ev: String = emit_target_event_tag if emit_target_event_tag != "" else "event.damage.received"
			var s_ev: String = emit_source_event_tag if emit_source_event_tag != "" else "event.damage.dealt"
			results.append({
				"attribute_id": target_attribute,
				"delta": -remaining_dmg,
				"requested_damage": raw_amount,
				"calculated_damage": final_dmg,
				"mitigated_damage": mitigated_dmg,
				"absorbed_damage": absorbed,
				"blocked_damage": 0.0,
				"prevented_damage": mitigated_dmg,
				"total_damage": final_dmg,
				"health_damage": remaining_dmg,
				"actual_health_delta": 0.0,
				"actual_health_damage": 0.0,
				"actual_shield_delta": 0.0,
				"actual_shield_damage": 0.0,
				"actual_total_damage": 0.0,
				"overkill": 0.0,
				"shield_absorbed": absorbed,
				"absorbed_by_shield": absorbed,
				"was_immune": false,
				"was_blocked": false,
				"is_crit": is_crit,
				"bonus_triggered": bonus_triggered,
				"damage_type": damage_type_tag,
				"source_name": src_actor_name,
				"target_name": tgt_actor_name,
				"failure_reason": "",
				"target_event_tag": t_ev,
				"source_event_tag": s_ev,
				"extra_effect": bonus_tag_extra_effect if bonus_triggered else null,
			})

	return results


## Точка расширения для пользовательских GDScript-подклассов.
func _compute_custom(
	_spec: RefCounted,
	_source_asc: Node,
	_target_asc: Node,
	_stack_count: int,
	_rng: RandomNumberGenerator
) -> Array[Dictionary]:
	return []


func _read_attr_from_spec_or_asc(spec: RefCounted, asc: Node, attr_id: String, is_source: bool) -> float:
	if attr_id == "":
		return 0.0
	if spec != null:
		var cap_dict: Dictionary = (spec.get("captured_source_attributes") if is_source else spec.get("captured_target_attributes")) as Dictionary
		if cap_dict != null and cap_dict.has(attr_id):
			return float(cap_dict[attr_id])
	if asc != null and is_instance_valid(asc) and asc.has_method("get_attribute_value"):
		return float(asc.call("get_attribute_value", attr_id, 0.0))
	return 0.0
