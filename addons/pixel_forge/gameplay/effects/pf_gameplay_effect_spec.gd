@tool
class_name PFGameplayEffectSpec
extends RefCounted
## Подготовленная спецификация применения Gameplay Effect (Pixel Forge v5.0).
## Содержит все параметры конкретного вызова (Set-by-Caller, захваченные атрибуты, контекст, RNG),
## оставляя сам Resource PFGameplayEffect полностью неизменяемым.

var effect: PFGameplayEffect = null
var context: PFGameplayContext = null
var level: int = 1
var initial_stacks: int = 1
var duration_override: float = -1.0
var period_override: float = -1.0
var set_by_caller: Dictionary = {}
var captured_source_attributes: Dictionary = {}
var captured_target_attributes: Dictionary = {}
var dynamic_asset_tags: PackedStringArray = PackedStringArray()
var dynamic_granted_tags: PackedStringArray = PackedStringArray()
var owner_ability_activation_id: int = 0
var bound_to_ability_lifetime: bool = false
var use_seeded_rng: bool = false
var rng_seed: int = 0
var rng_stream_id: int = 0


func is_valid() -> bool:
	return effect != null


func set_magnitude(key: String, value: float) -> PFGameplayEffectSpec:
	if not is_nan(value) and not is_inf(value):
		set_by_caller[key] = value
	return self


func has_magnitude(key: String) -> bool:
	return set_by_caller.has(key)


func get_magnitude(key: String, default_val: float = 0.0) -> float:
	if not set_by_caller.has(key):
		return default_val
	return float(set_by_caller[key])


func get_resolved_duration() -> float:
	if effect == null:
		return 0.0
	if effect.duration_policy == PFGameplayEffect.DurationPolicy.INSTANT:
		return 0.0
	if effect.duration_policy == PFGameplayEffect.DurationPolicy.INFINITE:
		return -1.0
	if duration_override >= 0.0:
		return duration_override
	if effect.duration_set_by_caller_key != "" and set_by_caller.has(effect.duration_set_by_caller_key):
		return maxf(0.0, float(set_by_caller[effect.duration_set_by_caller_key]))
	return maxf(0.0, effect.duration_sec)


func get_resolved_period() -> float:
	if effect == null or effect.duration_policy == PFGameplayEffect.DurationPolicy.INSTANT:
		return 0.0
	if period_override >= 0.0:
		return period_override
	return maxf(0.0, effect.period_sec)


func get_all_asset_tags() -> PackedStringArray:
	var out := PackedStringArray()
	if effect != null:
		for t in effect.asset_tags:
			out.append(String(t))
	for dt in dynamic_asset_tags:
		out.append(String(dt))
	return out


func get_all_granted_tags() -> PackedStringArray:
	var out := PackedStringArray()
	if effect != null:
		for t in effect.granted_tags:
			out.append(String(t))
	for dt in dynamic_granted_tags:
		out.append(String(dt))
	return out


func has_matching_tag(query_tag: String) -> bool:
	for t in get_all_asset_tags():
		if PFGameplayTagContainer.tag_matches_hierarchy(String(t), query_tag):
			return true
	for t in get_all_granted_tags():
		if PFGameplayTagContainer.tag_matches_hierarchy(String(t), query_tag):
			return true
	return false


func capture_source_attributes(source_asc: Node) -> void:
	captured_source_attributes.clear()
	if source_asc == null or not is_instance_valid(source_asc) or not source_asc.has_method("get_attribute_ids"):
		return
	var ids: PackedStringArray = source_asc.call("get_attribute_ids") as PackedStringArray
	for aid in ids:
		captured_source_attributes[String(aid)] = float(source_asc.call("get_attribute_value", String(aid), 0.0))


func capture_target_attributes(target_asc: Node) -> void:
	captured_target_attributes.clear()
	if target_asc == null or not is_instance_valid(target_asc) or not target_asc.has_method("get_attribute_ids"):
		return
	var ids: PackedStringArray = target_asc.call("get_attribute_ids") as PackedStringArray
	for aid in ids:
		captured_target_attributes[String(aid)] = float(target_asc.call("get_attribute_value", String(aid), 0.0))


func resolve_modifier_magnitude(mod: PFAttributeModifier, stack_count: int = 1) -> float:
	if mod == null:
		return 0.0
	var base_mag: float = mod.magnitude
	if mod.set_by_caller_key != "" and set_by_caller.has(mod.set_by_caller_key):
		base_mag = float(set_by_caller[mod.set_by_caller_key])
	if not mod.scale_by_stacks or stack_count <= 1:
		return base_mag
	match mod.operation:
		PFAttributeModifier.Operation.ADD, PFAttributeModifier.Operation.PERCENT_ADD:
			return base_mag * float(stack_count)
		PFAttributeModifier.Operation.MULTIPLY:
			return pow(base_mag, float(stack_count))
		PFAttributeModifier.Operation.DIVIDE:
			return pow(base_mag, float(stack_count))
		_:
			return base_mag


func get_strength_score() -> float:
	if effect == null:
		return 0.0
	if effect.strength_magnitude_key != "" and set_by_caller.has(effect.strength_magnitude_key):
		return absf(float(set_by_caller[effect.strength_magnitude_key]))
	var total: float = 0.0
	for m in effect.modifiers:
		if m != null:
			var v: float = resolve_modifier_magnitude(m, 1)
			if m.operation == PFAttributeModifier.Operation.MULTIPLY:
				total += absf(v - 1.0) * 100.0
			else:
				total += absf(v)
	if effect.execution != null:
		var ex_val: float = effect.execution.base_magnitude
		if effect.execution.set_by_caller_key != "" and set_by_caller.has(effect.execution.set_by_caller_key):
			ex_val = float(set_by_caller[effect.execution.set_by_caller_key])
		total += absf(ex_val)
	if total <= 0.00001:
		total = maxf(0.0, get_resolved_duration())
	return total


func duplicate_spec() -> PFGameplayEffectSpec:
	var s := PFGameplayEffectSpec.new()
	s.effect = effect
	s.context = context.duplicate_context() if context != null else null
	s.level = level
	s.initial_stacks = initial_stacks
	s.duration_override = duration_override
	s.period_override = period_override
	s.set_by_caller = set_by_caller.duplicate(true)
	s.captured_source_attributes = captured_source_attributes.duplicate(true)
	s.captured_target_attributes = captured_target_attributes.duplicate(true)
	s.dynamic_asset_tags = dynamic_asset_tags.duplicate()
	s.dynamic_granted_tags = dynamic_granted_tags.duplicate()
	s.owner_ability_activation_id = owner_ability_activation_id
	s.bound_to_ability_lifetime = bound_to_ability_lifetime
	s.use_seeded_rng = use_seeded_rng
	s.rng_seed = rng_seed
	s.rng_stream_id = rng_stream_id
	return s


static func make(
	p_effect: PFGameplayEffect,
	p_context: PFGameplayContext = null,
	p_level: int = 1
) -> PFGameplayEffectSpec:
	var s := PFGameplayEffectSpec.new()
	s.effect = p_effect
	s.context = p_context if p_context != null else PFGameplayContext.new()
	s.level = p_level
	if p_effect != null and p_effect.capture_source_attributes_on_spec and s.context != null:
		var src_asc: Node = s.context.get_valid_source_asc()
		if src_asc != null:
			s.capture_source_attributes(src_asc)
	return s
