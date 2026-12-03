@tool
class_name PFAbilitySpec
extends RefCounted
## Описание выданной конкретному актору способности (Pixel Forge v5.0).
## Связывает неизменяемый Resource PFGameplayAbility с владельцем, уровнем и источником выдачи.

var ability_handle: int = 0
var ability_id: String = ""
var definition: PFGameplayAbility = null
var level: int = 1
var grant_source: String = "manual"
var input_action: String = ""
var active_instance_ids: Array[int] = []
var metadata: Dictionary = {}


func is_valid() -> bool:
	return definition != null and ability_handle > 0


func has_active_instances() -> bool:
	return not active_instance_ids.is_empty()


func get_debug_dict() -> Dictionary:
	return {
		"ability_handle": ability_handle,
		"ability_id": ability_id,
		"display_name": definition.display_name if definition != null else ability_id,
		"level": level,
		"grant_source": grant_source,
		"input_action": input_action,
		"active_instances": active_instance_ids.duplicate(),
	}
