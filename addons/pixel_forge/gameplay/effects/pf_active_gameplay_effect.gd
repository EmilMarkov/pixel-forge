@tool
class_name PFActiveGameplayEffect
extends RefCounted
## Изолированный runtime-экземпляр активного Duration/Infinite Gameplay Effect на конкретном акторе (Pixel Forge v5.0).

var effect_handle: int = 0
var spec: PFGameplayEffectSpec = null
var effect_id: String = ""
var duration_total: float = 0.0
var remaining_duration: float = 0.0
var elapsed_time: float = 0.0
var period_sec: float = 0.0
var period_accumulator: float = 0.0
var period_executions_count: int = 0
var period_overflow_count: int = 0
var max_periods_per_tick: int = 16
var stack_count: int = 1
var is_paused: bool = false
var is_removed: bool = false
var start_game_time: float = 0.0
var source_node_id: int = 0
var owner_ability_activation_id: int = 0
var bound_to_ability_lifetime: bool = false

var active_modifier_handles: Array[int] = []
var granted_tag_handles: Array[int] = []
var active_cue_handles: Array[int] = []


func is_infinite() -> bool:
	return spec != null and spec.effect != null and spec.effect.duration_policy == PFGameplayEffect.DurationPolicy.INFINITE


func is_periodic() -> bool:
	return period_sec > 0.0001


func get_progress_01() -> float:
	if is_infinite() or duration_total <= 0.0001:
		return 0.0
	return clampf(1.0 - (remaining_duration / duration_total), 0.0, 1.0)


func get_stack_group_key(target_instance_id: int) -> String:
	if spec == null or spec.effect == null:
		return "none"
	match spec.effect.stack_group:
		PFGameplayEffect.StackGroup.BY_EFFECT:
			return "eff:" + effect_id
		PFGameplayEffect.StackGroup.BY_SOURCE:
			return "src:%d:%s" % [source_node_id, effect_id]
		PFGameplayEffect.StackGroup.BY_TARGET:
			return "tgt:%d:%s" % [target_instance_id, effect_id]
	return "eff:" + effect_id


func get_debug_dict() -> Dictionary:
	return {
		"effect_handle": effect_handle,
		"effect_id": effect_id,
		"display_name": spec.effect.display_name if (spec != null and spec.effect != null) else effect_id,
		"stack_count": stack_count,
		"max_stacks": spec.effect.max_stacks if (spec != null and spec.effect != null) else 1,
		"is_infinite": is_infinite(),
		"duration_total": duration_total,
		"remaining_duration": remaining_duration,
		"period_sec": period_sec,
		"period_executions": period_executions_count,
		"paused": is_paused,
		"granted_tags": spec.get_all_granted_tags() if spec != null else PackedStringArray(),
		"asset_tags": spec.get_all_asset_tags() if spec != null else PackedStringArray(),
		"owner_ability_activation_id": owner_ability_activation_id,
		"bound_to_ability_lifetime": bound_to_ability_lifetime,
	}
