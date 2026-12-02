@tool
class_name PFMaterialsModule
extends PFSubPlugin
## Независимый модуль 1.5: Pixel Material Studio.

const BASE_DIR := "res://addons/pixel_forge/rendering/materials/"


func _init() -> void:
	module_id = "materials"
	display_name = "1.5 Pixel Material Studio"
	category = "Rendering"
	version = "1.0.0"
	stage = 2
	status = "implemented"
	description = "Материалы для пиксельной графики (металл, стекло, камень, дерево, руна): нормали, свечение, влажность и шероховатость."
	node_types = [
		{"name": "PFMaterialSprite2D", "base": "Sprite2D", "script": BASE_DIR + "pf_material_sprite_2d.gd", "icon": "ShaderMaterial"},
	]
	preset_ids = ["forged_metal", "stained_glass", "wet_stone", "aged_wood", "glowing_rune"]


func create_preset(id: String) -> PFPreset:
	return PFMaterialPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFMaterialSprite2D
