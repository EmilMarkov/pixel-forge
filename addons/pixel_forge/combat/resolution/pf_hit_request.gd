@tool
class_name PFHitRequest
extends RefCounted
## Валидированный запрос на разрешение боевого попадания (Pixel Forge v5.1, §27).
## Не изменяет характеристики на этапе геометрического обнаружения — передаётся строго в PFHitResolver.

var hit_id: int = 0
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
var hit_group: String = "main"
var damage_scale: float = 1.0
var poise_scale: float = 1.0
var rng_seed: int = 0
var rng_stream_id: String = "combat_hit"
var simulation_tick: int = 0
var event_time: float = 0.0
var is_projectile: bool = false
var captured_source_attributes: Dictionary = {}
