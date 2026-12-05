@tool
class_name PFClothModule
extends PFSubPlugin
## Дополнительный модуль: Dynamic Cloth 2D.

const BASE_DIR := "res://addons/pixel_forge/environment/cloth/"


func _init() -> void:
	module_id = "dynamic_cloth"
	display_name = "Dynamic Cloth 2D"
	category = "Environment"
	version = "1.0.0"
	stage = 3
	status = "implemented"
	description = "2D симуляция ткани на физике Верле: замковые знамёна, флаги и занавески с реакцией на ветер и героя."
	node_types = [
		{"name": "PFClothBanner2D", "base": "Node2D", "script": BASE_DIR + "pf_cloth_banner_2d.gd", "icon": "Polygon2D"},
		{"name": "PFClothCurtain2D", "base": "Node2D", "script": BASE_DIR + "pf_cloth_curtain_2d.gd", "icon": "Polygon2D"},
	]
	preset_ids = ["castle_banner", "battle_flag", "velvet_curtain", "tattered_pennant", "silk_tapestry"]


func create_preset(id: String) -> PFPreset:
	return PFClothPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFClothBanner2D
