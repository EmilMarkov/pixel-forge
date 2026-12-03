@tool
class_name PFHitResult
extends RefCounted
## Структурированный, согласованный результат боевого попадания (Pixel Forge v5.1.1, §§28, 45, 67).
## Разделяет категорию исхода (`outcome`), диагностический код отказа (`rejection_code`),
## отдельные числовые метрики урона и независимые флаги (`critical_hit`, `staggered`, `guard_broken`, `killed_target`).

enum HitOutcome {
	HIT = 0,
	BLOCKED = 1,
	PARRIED = 2,
	DODGED = 3,
	IMMUNE = 4,
	GUARD_BREAK = 5,
	REJECTED = 6,
	INVALID_TARGET = 7,
	ALREADY_HIT = 8,
	CANCELLED = 9,
}

const OUTCOME_NAMES: Array[String] = [
	"HIT", "BLOCKED", "PARRIED", "DODGED", "IMMUNE",
	"GUARD_BREAK", "REJECTED", "INVALID_TARGET", "ALREADY_HIT", "CANCELLED"
]

var hit_id: int = 0
var attack_instance_id: int = 0
var ability_activation_id: int = 0
var window_occurrence_id: int = 0
var source: Node = null
var target: Node = null
var source_name: String = ""
var target_name: String = ""
var target_entity_id: int = 0
var hitbox_id: String = ""
var hurtbox_id: String = ""
var body_region: String = "body.torso"
var outcome: HitOutcome = HitOutcome.REJECTED

var contact_position: Vector2 = Vector2.ZERO
var contact_normal: Vector2 = Vector2.LEFT
var attack_direction: Vector2 = Vector2.RIGHT

# Точные числовые метрики урона (§§45, 48):
# - requested_damage:        урон до защиты/брони/сопротивлений
# - calculated_damage:       итоговый урон после защиты/брони/сопротивлений
# - shield_absorbed:         количество ВХОДЯЩЕГО урона, поглощённого щитом (= actual_shield_damage / shield_damage_multiplier!)
# - actual_shield_damage:    фактический расход ресурса `shield` (= -actual_shield_delta)
# - actual_health_damage:    фактический расход ресурса `health` (= -actual_health_delta)
# - actual_total_damage:     фактически применённый входящий урон по цели (= shield_absorbed + actual_health_damage)
# - combined_resource_damage:суммарное уменьшение ресурсов цели (= actual_shield_damage + actual_health_damage)
var requested_damage: float = 0.0
var calculated_damage: float = 0.0
var mitigated_damage: float = 0.0
var blocked_damage: float = 0.0
var prevented_damage: float = 0.0
var shield_absorbed: float = 0.0
var actual_shield_delta: float = 0.0
var actual_health_delta: float = 0.0
var actual_health_damage: float = 0.0
var actual_shield_damage: float = 0.0
var actual_total_damage: float = 0.0
var combined_resource_damage: float = 0.0
var overkill: float = 0.0

var poise_damage: float = 0.0
var actual_poise_delta: float = 0.0
var guard_damage: float = 0.0
var actual_guard_delta: float = 0.0

# Независимые флаги результата
var critical_hit: bool = false
var blocked: bool = false
var parried: bool = false
var perfect_parry: bool = false
var dodged: bool = false
var perfect_dodge: bool = false
var immune: bool = false
var guard_broken: bool = false
var staggered: bool = false
var killed_target: bool = false
var killed_by_on_hit_effect: bool = false

var reaction_type: String = ""
var knockback_vector: Vector2 = Vector2.ZERO
var damage_types: PackedStringArray = PackedStringArray()
var damage_breakdown: Array[Dictionary] = []
var applied_effect_handles: Array[int] = []
var failure_reason: String = ""
var rejection_code: String = "" ## Стандартизированный код диагностики (§67)

var geometry_source: String = "logical_pose"
var geometry_accuracy: String = "exact_discrete"
var sweep_sample_count: int = 1
var estimated_geom_error_px: float = 0.0
var guaranteed_error_bound_px: float = -1.0
var sampling_error_within_tolerance: bool = false
var guaranteed_coverage: bool = false
var geometry_errors: Dictionary = {}
var simulation_tick: int = 0
var world_simulation_tick: int = 0
var world_contact_fraction: float = 1.0
var world_contact_time: float = 0.0
var source_local_gameplay_time: float = 0.0
var target_local_gameplay_time: float = 0.0
var detection_time: float = 0.0
var estimated_contact_time: float = 0.0
var resolution_time: float = 0.0
var contact_time_accuracy: String = ""
var event_time: float = 0.0


func get_outcome_name() -> String:
	return OUTCOME_NAMES[clampi(int(outcome), 0, OUTCOME_NAMES.size() - 1)]


func is_accepted_hit() -> bool:
	return outcome == HitOutcome.HIT or outcome == HitOutcome.GUARD_BREAK


func is_defended() -> bool:
	return outcome == HitOutcome.BLOCKED or outcome == HitOutcome.PARRIED or outcome == HitOutcome.DODGED or outcome == HitOutcome.IMMUNE


func to_dict() -> Dictionary:
	return {
		"hit_id": hit_id,
		"attack_instance_id": attack_instance_id,
		"ability_activation_id": ability_activation_id,
		"window_occurrence_id": window_occurrence_id,
		"source_name": source_name,
		"target_name": target_name,
		"hitbox_id": hitbox_id,
		"hurtbox_id": hurtbox_id,
		"body_region": body_region,
		"outcome": get_outcome_name(),
		"contact_position": contact_position,
		"contact_normal": contact_normal,
		"attack_direction": attack_direction,
		"requested_damage": requested_damage,
		"calculated_damage": calculated_damage,
		"mitigated_damage": mitigated_damage,
		"blocked_damage": blocked_damage,
		"prevented_damage": prevented_damage,
		"shield_absorbed": shield_absorbed,
		"actual_shield_delta": actual_shield_delta,
		"actual_health_delta": actual_health_delta,
		"actual_health_damage": actual_health_damage,
		"actual_shield_damage": actual_shield_damage,
		"actual_total_damage": actual_total_damage,
		"combined_resource_damage": combined_resource_damage,
		"overkill": overkill,
		"poise_damage": poise_damage,
		"actual_poise_delta": actual_poise_delta,
		"guard_damage": guard_damage,
		"actual_guard_delta": actual_guard_delta,
		"critical_hit": critical_hit,
		"blocked": blocked,
		"parried": parried,
		"perfect_parry": perfect_parry,
		"dodged": dodged,
		"perfect_dodge": perfect_dodge,
		"immune": immune,
		"guard_broken": guard_broken,
		"staggered": staggered,
		"killed_target": killed_target,
		"killed_by_on_hit_effect": killed_by_on_hit_effect,
		"reaction_type": reaction_type,
		"knockback_vector": knockback_vector,
		"damage_types": damage_types,
		"damage_breakdown": damage_breakdown.duplicate(true),
		"applied_effect_handles": applied_effect_handles.duplicate(),
		"failure_reason": failure_reason,
		"rejection_code": rejection_code,
		"geometry_source": geometry_source,
		"geometry_accuracy": geometry_accuracy,
		"sweep_sample_count": sweep_sample_count,
		"estimated_geom_error_px": estimated_geom_error_px,
		"guaranteed_error_bound_px": guaranteed_error_bound_px,
		"sampling_error_within_tolerance": sampling_error_within_tolerance,
		"guaranteed_coverage": guaranteed_coverage,
		"geometry_errors": geometry_errors.duplicate(true),
		"simulation_tick": simulation_tick,
		"world_simulation_tick": world_simulation_tick,
		"world_contact_fraction": world_contact_fraction,
		"world_contact_time": world_contact_time,
		"source_local_gameplay_time": source_local_gameplay_time,
		"target_local_gameplay_time": target_local_gameplay_time,
		"detection_time": detection_time,
		"estimated_contact_time": estimated_contact_time,
		"resolution_time": resolution_time,
		"contact_time_accuracy": contact_time_accuracy,
		"event_time": event_time,
	}
