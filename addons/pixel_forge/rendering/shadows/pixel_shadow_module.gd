@tool
class_name PFShadowModule
extends PFSubPlugin
## Дополнительный модуль: Pixel Shadow Engine.

const BASE_DIR := "res://addons/pixel_forge/rendering/shadows/"


func _init() -> void:
	module_id = "pixel_shadow"
	display_name = "Pixel Shadow Engine"
	category = "Rendering"
	version = "1.0.0"
	stage = 2
	status = "implemented"
	description = "Контактные овальные тени, псевдообъём и направленные силуэты с учётом условной высоты объектов."
	node_types = [
		{"name": "PFDropShadow2D", "base": "Node2D", "script": BASE_DIR + "pf_drop_shadow_2d.gd", "icon": "LightOccluder2D"},
		{"name": "PFHeightShadow2D", "base": "Node2D", "script": BASE_DIR + "pf_height_shadow_2d.gd", "icon": "LightOccluder2D"},
	]
	preset_ids = ["contact_oval", "side_drop", "long_sunset", "topdown_34"]


func create_preset(id: String) -> PFPreset:
	return PFShadowPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFDropShadow2D or target is PFHeightShadow2D
