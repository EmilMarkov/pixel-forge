@tool
class_name PFActiveGameplayEffect
extends RefCounted
## Изолированный runtime-экземпляр активного Duration/Infinite Gameplay Effect на конкретном акторе (Pixel Forge v5.0.1).
## Состояния жизненного цикла: PENDING -> APPLYING -> ACTIVE -> REMOVING -> REMOVED.

enum LifecycleState {
	PENDING = 0,
	APPLYING = 1,
	ACTIVE = 2,
	REMOVING = 3,
	REMOVED = 4,
}

const LIFECYCLE_NAMES: Array[String] = ["PENDING", "APPLYING", "ACTIVE", "REMOVING", "REMOVED"]

var effect_handle: int = 0
var application_id: int = 0
var spec: PFGameplayEffectSpec = null
var effect_id: String = ""
var lifecycle_state: LifecycleState = LifecycleState.PENDING
var duration_total: float = 0.0
var remaining_duration: float = 0.0
var elapsed_time: float = 0.0
var period_sec: float = 0.0
var period_accumulator: float = 0.0
var period_executions_count: int = 0
var period_overflow_count: int = 0
var pending_periods: int = 0
var dropped_periods: int = 0
var remaining_time_debt: float = 0.0
## Остаток времени симуляции, переносимый при срабатывании max_periods_per_tick в CARRY_TIME_DEBT (v5.1 §4.5).
var carryover_sim_dt: float = 0.0
var max_periods_per_tick: int = 16
var stack_count: int = 1
var is_paused: bool = false
var is_removed: bool = false
var start_game_time: float = 0.0
var created_on_tick: int = -1
var source_node_id: int = 0
var owner_ability_activation_id: int = 0
var bound_to_ability_lifetime: bool = false

## Таблица аренд (leases) для безопасного совместного владения stacking-эффектами (v5.0.1 §17 + v5.1 §4.4).
## Разделяем фактические вклады leases, независимые стаки (`unbound_stacks`) и права удержания (`owner_leases` / `has_unbound_application`).
## lease_id: int -> { "lease_id": int, "activation_id": int, "stacks_contributed": int }
var owner_leases: Dictionary = {}
var _next_lease_id: int = 1
var has_unbound_application: bool = false
var unbound_stacks: int = 0

var active_modifier_handles: Array[int] = []
var granted_tag_handles: Array[int] = []
var active_cue_handles: Array[int] = []


func get_lifecycle_name() -> String:
	return LIFECYCLE_NAMES[clampi(int(lifecycle_state), 0, LIFECYCLE_NAMES.size() - 1)]


func is_active_or_applying() -> bool:
	return lifecycle_state == LifecycleState.APPLYING or lifecycle_state == LifecycleState.ACTIVE


func add_owner_lease(activation_id: int, stacks_contributed: int = 1) -> int:
	var lid: int = _next_lease_id
	_next_lease_id += 1
	owner_leases[lid] = {
		"lease_id": lid,
		"activation_id": activation_id,
		"stacks_contributed": maxi(0, stacks_contributed),
	}
	return lid


func release_owner_lease(lease_id: int) -> Dictionary:
	if not owner_leases.has(lease_id):
		return {"found": false, "stacks_contributed": 0, "remaining_leases": owner_leases.size()}
	var rec: Dictionary = owner_leases[lease_id] as Dictionary
	owner_leases.erase(lease_id)
	return {
		"found": true,
		"stacks_contributed": int(rec.get("stacks_contributed", 0)),
		"remaining_leases": owner_leases.size(),
	}


func has_any_owner_lease() -> bool:
	return not owner_leases.is_empty()


func get_total_lease_contributed_stacks() -> int:
	var total: int = 0
	for lid in owner_leases.keys():
		var rec: Dictionary = owner_leases[lid] as Dictionary
		total += maxi(0, int(rec.get("stacks_contributed", 0)))
	return total


## Согласует учёт вкладов при естественном истечении одного стака (REMOVE_SINGLE_STACK_AND_REFRESH, v5.1 §4.4).
func consume_expired_stack() -> void:
	if unbound_stacks > 0:
		unbound_stacks -= 1
		return
	var lids: Array = owner_leases.keys()
	lids.sort()
	for lid in lids:
		var rec: Dictionary = owner_leases[lid] as Dictionary
		var sc: int = int(rec.get("stacks_contributed", 0))
		if sc > 0:
			rec["stacks_contributed"] = sc - 1
			return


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
		"application_id": application_id,
		"effect_id": effect_id,
		"lifecycle_state": get_lifecycle_name(),
		"display_name": spec.effect.display_name if (spec != null and spec.effect != null) else effect_id,
		"stack_count": stack_count,
		"max_stacks": spec.effect.max_stacks if (spec != null and spec.effect != null) else 1,
		"is_infinite": is_infinite(),
		"duration_total": duration_total,
		"remaining_duration": remaining_duration,
		"period_sec": period_sec,
		"period_executions": period_executions_count,
		"pending_periods": pending_periods,
		"dropped_periods": dropped_periods,
		"period_overflow_count": period_overflow_count,
		"remaining_time_debt": remaining_time_debt,
		"paused": is_paused,
		"granted_tags": spec.get_all_granted_tags() if spec != null else PackedStringArray(),
		"asset_tags": spec.get_all_asset_tags() if spec != null else PackedStringArray(),
		"owner_ability_activation_id": owner_ability_activation_id,
		"bound_to_ability_lifetime": bound_to_ability_lifetime,
		"owner_leases_count": owner_leases.size(),
		"has_unbound_application": has_unbound_application,
	}
