@tool
class_name PFReflectionModule
extends PFSubPlugin
## Независимый модуль 1.2: Pixel Reflection System.

const BASE_DIR := "res://addons/pixel_forge/rendering/reflections/"


func _init() -> void:
	module_id = "reflection"
	display_name = "1.2 Pixel Reflection System"
	category = "Rendering"
	version = "1.0.0"
	stage = 2
	status = "implemented"
	description = "Пиксельные отражения в воде, лужах и зеркалах с квантованными волнами, кромкой и настройкой яркости."
	node_types = [
		{"name": "PFReflectionSurface2D", "base": "Node2D", "script": BASE_DIR + "pf_reflection_surface_2d.gd", "icon": "SubViewport"},
	]
	preset_ids = ["calm_pond", "rain_puddle", "gothic_mirror", "underground_river", "toxic_pool"]


func create_preset(id: String) -> PFPreset:
	return PFReflectionPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFReflectionSurface2D
