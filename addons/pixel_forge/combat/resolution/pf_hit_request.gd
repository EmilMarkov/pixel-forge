@tool
class_name PFHitRequest
extends RefCounted
## Валидированный запрос на разрешение боевого попадания (Pixel Forge v5.1.1, §§27, 36-37).
## Не изменяет характеристики на этапе геометрического обнаружения — передаётся строго в PFHitResolver.

var hit_id: int = 0
var operation_token: int = 0
var attack_instance_id: int = 0
var ability_activation_id: int = 0
var attack_instance: PFAttackInstance = null
var attack_definition: PFAttackDefinition = null
var candidate: PFHitCandidate = null
var damage_profile: PFDamageProfile = null
var combat_context: PFCombatContext = null
var hit_registry: PFHitRegistry = null

var source_entity: Node = null
var source_asc: Node = null
var source_combat: Node = null
var target_entity: Node = null
var target_entity_id: int = 0
var target_asc: Node = null
var target_combat: Node = null
var hurtbox: PFHurtbox2D = null

var window_id: String = ""
var window_occurrence_id: int = 0
var attack_priority: int = 10
var source_stable_id: String = ""
var hit_group: String = "main"
var damage_scale: float = 1.0
var poise_scale: float = 1.0
var rng_seed: int = 0
var rng_stream_id: String = "combat_hit"

# Временные метаданные попадания (§36 + §3.1: строгое разделение мирового и локальных доменов времени!)
var simulation_tick: int = 0
var world_simulation_tick: int = 0
var world_contact_fraction: float = 1.0
var world_contact_time: float = 0.0
var world_contact_quantized_key: int = 0       ## Квантованный целый ключ мирового времени для строгого компаратора (§3.6)
var has_world_contact_time: bool = false
var source_local_gameplay_time: float = 0.0
var target_local_gameplay_time: float = 0.0
var has_target_local_gameplay_time: bool = false
var tick_start_time: float = 0.0
var tick_duration: float = 0.0
var contact_time_01: float = 1.0
var detection_time: float = 0.0
var estimated_contact_time: float = 0.0
var resolution_time: float = 0.0
var event_time: float = 0.0                ## Каноническое время попадания (== estimated_contact_time при наличии!)
var contact_time_accuracy: String = "tick_end"


func compute_world_contact_quantized_key() -> int:
	var t_val: float = world_contact_time if has_world_contact_time else estimated_contact_time
	world_contact_quantized_key = int(round(t_val * 100000.0))
	return world_contact_quantized_key

var is_projectile: bool = false
var allow_natural_completion_grace: bool = false
var valid_until_tick: int = -1
var captured_source_attributes: Dictionary = {}

# Однократная идемпотентность самого запроса (§37: защита не зависит от вытеснения из глобального буфера!)
var _processed_once: bool = false
var _last_result_id: int = 0
