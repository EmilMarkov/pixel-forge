@tool
class_name PFSecondaryMotionModule
extends PFSubPlugin
## Независимый модуль 2.3: Secondary Motion 2D.

const BASE_DIR := "res://addons/pixel_forge/environment/secondary_motion/"


func _init() -> void:
	module_id = "secondary_motion"
	display_name = "Secondary Motion & Chains 2D"
	category = "Environment"
	version = "2.0.0"
	stage = 3
	status = "implemented"
	description = "Физика Верле и пружины для декораций и подвесов окружения: цепи, верёвки, кабели, знамёна и фонари."
	node_types = [
		{"name": "PFVerletChain2D", "base": "Node2D", "script": BASE_DIR + "pf_verlet_chain_2d.gd", "icon": "Line2D"},
		{"name": "PFSecondaryAttach2D", "base": "Node2D", "script": BASE_DIR + "pf_secondary_attach_2d.gd", "icon": "Node2D"},
	]
	preset_ids = ["hero_scarf", "flowing_hair", "heavy_cape", "iron_chain", "rope_bridge", "fox_tail"]


func create_preset(id: String) -> PFPreset:
	return PFSecondaryPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFVerletChain2D or target is PFSecondaryAttach2D
