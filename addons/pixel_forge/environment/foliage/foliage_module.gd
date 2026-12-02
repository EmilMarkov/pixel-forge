@tool
class_name PFFoliageModule
extends PFSubPlugin
## Независимый модуль 4.2: Interactive Foliage.

const BASE_DIR := "res://addons/pixel_forge/environment/foliage/"


func _init() -> void:
	module_id = "foliage"
	display_name = "4.2 Interactive Foliage"
	category = "Environment"
	version = "1.0.0"
	stage = 4
	status = "implemented"
	description = "Интерактивная трава и цветы (отклонение от персонажей, бегущие волны ветра, лепестки) и деревья с качающейся кроной и осыпающейся листвой."
	node_types = [
		{"name": "PFFoliageField2D", "base": "Node2D", "script": BASE_DIR + "pf_foliage_field_2d.gd", "icon": "Polygon2D"},
		{"name": "PFWindSwayTree2D", "base": "Node2D", "script": BASE_DIR + "pf_wind_sway_tree_2d.gd", "icon": "Node2D"},
	]
	preset_ids = [
		"harbor_reeds",
		"dark_forest_grass",
		"autumn_meadow",
		"courtyard_willow",
	]


func create_preset(id: String) -> PFPreset:
	return PFFoliagePreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFFoliageField2D or target is PFWindSwayTree2D
