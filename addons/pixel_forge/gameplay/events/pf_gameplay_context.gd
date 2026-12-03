@tool
class_name PFGameplayContext
extends RefCounted
## Единый типизированный игровой контекст для способностей, эффектов, событий и Gameplay Cues (Pixel Forge v5.0).
## Безопасно хранит ссылки на узлы Godot: все методы чтения проверяют `is_instance_valid(...)`,
## чтобы уничтожение источника или цели в середине эффекта/задачи никогда не приводило к крашу.

enum PresentationScope {
	LOCAL_ACTOR = 0,
	WORLD_POSITION = 1,
	LOCAL_PLAYER_ONLY = 2,
	GLOBAL_CAMERA = 3,
}

var source_node: Node = null
var source_asc: Node = null
var target_node: Node = null
var target_asc: Node = null
var instigator: Node = null

var ability_id: String = ""
var activation_id: int = 0
var effect_handle: int = 0
var animation_instance_id: int = 0

var damage_type: String = ""
var hit_position: Vector2 = Vector2.ZERO
var hit_direction: Vector2 = Vector2.RIGHT
var hit_normal: Vector2 = Vector2.UP
var has_hit_position: bool = false
var magnitude: float = 0.0
var level: int = 1

var target_data: RefCounted = null
var presentation_scope: PresentationScope = PresentationScope.LOCAL_ACTOR
var metadata: Dictionary = {}


func get_valid_source_node() -> Node:
	return source_node if (source_node != null and is_instance_valid(source_node)) else null


func get_valid_source_asc() -> Node:
	return source_asc if (source_asc != null and is_instance_valid(source_asc)) else null


func get_valid_target_node() -> Node:
	return target_node if (target_node != null and is_instance_valid(target_node)) else null


func get_valid_target_asc() -> Node:
	return target_asc if (target_asc != null and is_instance_valid(target_asc)) else null


func get_valid_instigator() -> Node:
	if instigator != null and is_instance_valid(instigator):
		return instigator
	return get_valid_source_node()


func get_source_world_position() -> Vector2:
	var n: Node = get_valid_source_node()
	if n is Node2D:
		return (n as Node2D).global_position
	return Vector2.ZERO


func get_target_world_position() -> Vector2:
	if has_hit_position:
		return hit_position
	var n: Node = get_valid_target_node()
	if n is Node2D:
		return (n as Node2D).global_position
	return get_source_world_position()


func duplicate_context() -> PFGameplayContext:
	var c := PFGameplayContext.new()
	c.source_node = get_valid_source_node()
	c.source_asc = get_valid_source_asc()
	c.target_node = get_valid_target_node()
	c.target_asc = get_valid_target_asc()
	c.instigator = get_valid_instigator()
	c.ability_id = ability_id
	c.activation_id = activation_id
	c.effect_handle = effect_handle
	c.animation_instance_id = animation_instance_id
	c.damage_type = damage_type
	c.hit_position = hit_position
	c.hit_direction = hit_direction
	c.hit_normal = hit_normal
	c.has_hit_position = has_hit_position
	c.magnitude = magnitude
	c.level = level
	c.target_data = target_data
	c.presentation_scope = presentation_scope
	c.metadata = metadata.duplicate(true)
	return c


func to_dict() -> Dictionary:
	var src_n: Node = get_valid_source_node()
	var tgt_n: Node = get_valid_target_node()
	return {
		"source_name": src_n.name if src_n != null else "",
		"target_name": tgt_n.name if tgt_n != null else "",
		"ability_id": ability_id,
		"activation_id": activation_id,
		"effect_handle": effect_handle,
		"animation_instance_id": animation_instance_id,
		"damage_type": damage_type,
		"hit_position": hit_position,
		"hit_direction": hit_direction,
		"magnitude": magnitude,
		"level": level,
		"presentation_scope": presentation_scope,
		"metadata": metadata.duplicate(true),
	}


static func make(
	p_source_node: Node = null,
	p_source_asc: Node = null,
	p_target_node: Node = null,
	p_target_asc: Node = null,
	p_ability_id: String = "",
	p_activation_id: int = 0
) -> PFGameplayContext:
	var c := PFGameplayContext.new()
	c.source_node = p_source_node
	c.source_asc = p_source_asc
	c.target_node = p_target_node
	c.target_asc = p_target_asc
	c.instigator = p_source_node
	c.ability_id = p_ability_id
	c.activation_id = p_activation_id
	return c
