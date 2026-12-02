@tool
class_name PFPreset
extends Resource
## Базовый ресурс пресета Pixel Forge. Каждый модуль наследует PFPreset
## для сериализации параметров и применения к нодам в редакторе и рантайме.

@export var preset_id: String = ""
@export var display_name: String = ""
@export var module_id: String = ""
@export_multiline var description: String = ""


func apply_to(_target: Node) -> void:
	pass


func to_dict() -> Dictionary:
	return {
		"preset_id": preset_id,
		"display_name": display_name,
		"module_id": module_id,
		"description": description,
	}
