@tool
class_name PFHitCandidate
extends RefCounted
## Геометрически обнаруженный кандидат на попадание до валидации и применения эффектов (Pixel Forge v5.1.1, §27).

var candidate_id: int = 0
var target_entity: Node = null
var target_entity_id: int = 0
var target_stable_id: String = ""
var source_stable_id: String = ""
var target_asc: Node = null
var target_combat: Node = null
var hitbox_definition: PFHitboxDefinition = null
var hitbox_id: String = ""
var hit_group: String = "main"
var hitbox_priority: int = 10
var attack_priority: int = 10
var damage_multiplier: float = 1.0
var hurtbox: PFHurtbox2D = null
var hurtbox_id: String = ""
var body_region: String = "body.torso"
var hurtbox_priority: int = 10
var collider_object: Object = null

var contact_position: Vector2 = Vector2.ZERO
var contact_normal: Vector2 = Vector2.LEFT
var attack_direction: Vector2 = Vector2.RIGHT
var contact_time_01: float = 0.5        ## Нормализованное время контакта внутри физического тика [0..1]
var estimated_contact_time: float = 0.0 ## Оценочное игровое время контакта (tick_start + dt * contact_time_01, §36)
var contact_time_accuracy: String = "interval_sampled"
var geometry_source: String = "logical_pose"
var geometry_accuracy: String = "exact_discrete" # exact_discrete | swept_adaptive | swept_budget_limited | swept_nonlinear_approx | discrete_single_pose_fallback | teleport_guard_current_only | facing_flip_current_only
var sweep_sample_count: int = 1
var estimated_geom_error_px: float = 0.0
var guaranteed_error_bound_px: float = -1.0
var sampling_error_within_tolerance: bool = false
var guaranteed_coverage: bool = false
var sampling_budget_exceeded: bool = false
var geometry_errors: Dictionary = {}
var window_id: String = ""
var window_occurrence_id: int = 0
var rejected_reason: String = ""


func is_target_valid() -> bool:
	return target_entity != null and is_instance_valid(target_entity)


func get_debug_dict() -> Dictionary:
	return {
		"candidate_id": candidate_id,
		"target": target_entity.name if is_target_valid() else "<invalid>",
		"hitbox_id": hitbox_id,
		"hurtbox_id": hurtbox_id,
		"body_region": body_region,
		"contact_pos": contact_position,
		"contact_normal": contact_normal,
		"t01": contact_time_01,
		"estimated_contact_time": estimated_contact_time,
		"geom_source": geometry_source,
		"geom_accuracy": geometry_accuracy,
		"samples": sweep_sample_count,
		"err_px": estimated_geom_error_px,
		"guaranteed_error_bound_px": guaranteed_error_bound_px,
		"sampling_error_within_tolerance": sampling_error_within_tolerance,
		"guaranteed_coverage": guaranteed_coverage,
		"budget_exceeded": sampling_budget_exceeded,
		"window_id": window_id,
		"window_occurrence_id": window_occurrence_id,
		"rejected_reason": rejected_reason,
	}
