@tool
class_name PFCombatContext
extends RefCounted
## Структурированный боевой контекст операции поверх PFGameplayContext (Pixel Forge v5.1, §8).
## Не дублирует функциональность Gameplay Context — хранит его внутри и расширяет боевой геометрией и идентификаторами.

var gameplay_context: PFGameplayContext = null

var attacker: Node = null
var defender: Node = null
var source_asc: Node = null
var target_asc: Node = null
var source_combat: Node = null
var target_combat: Node = null

var ability_activation_id: int = 0
var attack_instance_id: int = 0
var attack_definition: Resource = null
var weapon_id: String = ""
var hitbox_id: String = ""
var hurtbox_id: String = ""
var body_region: String = ""
var damage_profile: Resource = null

var attack_direction: Vector2 = Vector2.RIGHT
var contact_position: Vector2 = Vector2.ZERO
var contact_normal: Vector2 = Vector2.LEFT
var logical_geometry: Dictionary = {}
var visual_geometry: Dictionary = {}

var simulation_tick: int = 0
var event_time: float = 0.0
var rng_seed: int = 0
var rng_stream_id: String = "combat"
var metadata: Dictionary = {}


func _init() -> void:
	gameplay_context = PFGameplayContext.new()


func get_valid_attacker() -> Node:
	return attacker if (attacker != null and is_instance_valid(attacker)) else null


func get_valid_defender() -> Node:
	return defender if (defender != null and is_instance_valid(defender)) else null


func get_valid_source_asc() -> Node:
	return source_asc if (source_asc != null and is_instance_valid(source_asc)) else null


func get_valid_target_asc() -> Node:
	return target_asc if (target_asc != null and is_instance_valid(target_asc)) else null


func get_valid_source_combat() -> Node:
	return source_combat if (source_combat != null and is_instance_valid(source_combat)) else null


func get_valid_target_combat() -> Node:
	return target_combat if (target_combat != null and is_instance_valid(target_combat)) else null


func sync_to_gameplay_context() -> PFGameplayContext:
	if gameplay_context == null:
		gameplay_context = PFGameplayContext.new()
	gameplay_context.source_node = attacker
	gameplay_context.source_asc = source_asc
	gameplay_context.target_node = defender
	gameplay_context.target_asc = target_asc
	gameplay_context.activation_id = ability_activation_id
	gameplay_context.hit_position = contact_position
	gameplay_context.has_hit_position = true
	gameplay_context.hit_normal = contact_normal
	gameplay_context.hit_direction = attack_direction
	gameplay_context.metadata["event_socket_world_logical"] = logical_geometry.get("point", contact_position)
	gameplay_context.metadata["event_socket_world_visual"] = visual_geometry.get("point", contact_position)
	gameplay_context.metadata["attack_instance_id"] = attack_instance_id
	gameplay_context.metadata["hitbox_id"] = hitbox_id
	gameplay_context.metadata["hurtbox_id"] = hurtbox_id
	gameplay_context.metadata["body_region"] = body_region
	gameplay_context.metadata["weapon_id"] = weapon_id
	return gameplay_context


func duplicate_context() -> PFCombatContext:
	var c := PFCombatContext.new()
	c.gameplay_context = gameplay_context.duplicate_context() if gameplay_context != null else PFGameplayContext.new()
	c.attacker = attacker
	c.defender = defender
	c.source_asc = source_asc
	c.target_asc = target_asc
	c.source_combat = source_combat
	c.target_combat = target_combat
	c.ability_activation_id = ability_activation_id
	c.attack_instance_id = attack_instance_id
	c.attack_definition = attack_definition
	c.weapon_id = weapon_id
	c.hitbox_id = hitbox_id
	c.hurtbox_id = hurtbox_id
	c.body_region = body_region
	c.damage_profile = damage_profile
	c.attack_direction = attack_direction
	c.contact_position = contact_position
	c.contact_normal = contact_normal
	c.logical_geometry = logical_geometry.duplicate(true)
	c.visual_geometry = visual_geometry.duplicate(true)
	c.simulation_tick = simulation_tick
	c.event_time = event_time
	c.rng_seed = rng_seed
	c.rng_stream_id = rng_stream_id
	c.metadata = metadata.duplicate(true)
	return c


static func make(
	p_attacker: Node,
	p_source_asc: Node,
	p_source_combat: Node,
	p_attack_def: Resource = null,
	p_attack_instance_id: int = 0,
	p_activation_id: int = 0
) -> PFCombatContext:
	var ctx := PFCombatContext.new()
	ctx.attacker = p_attacker
	ctx.source_asc = p_source_asc
	ctx.source_combat = p_source_combat
	ctx.attack_definition = p_attack_def
	ctx.attack_instance_id = p_attack_instance_id
	ctx.ability_activation_id = p_activation_id
	ctx.sync_to_gameplay_context()
	return ctx
