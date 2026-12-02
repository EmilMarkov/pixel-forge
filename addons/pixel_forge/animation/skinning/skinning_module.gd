@tool
class_name PFSkinningModule
extends PFSubPlugin
## Флагманский независимый модуль 2.0: Pixel Skinning System.

const BASE_DIR := "res://addons/pixel_forge/animation/skinning/"


func _init() -> void:
	module_id = "pixel_skinning"
	display_name = "2.0 Pixel Skinning System"
	category = "Animation"
	version = "2.0.0"
	stage = 3
	status = "implemented"
	description = "Реалтайм-скиннинг пиксельных персонажей в SubViewport: скелет FK/IK, послойные позы, единая селективная 1px обводка, relight и динамический свет."
	node_types = [
		{"name": "PFPixelSkin2D", "base": "Node2D", "script": BASE_DIR + "pf_pixel_skin_2d.gd", "icon": "Skeleton2D"},
		{"name": "PFPixelSkeleton2D", "base": "Node2D", "script": BASE_DIR + "pf_pixel_skeleton_2d.gd", "icon": "Bone2D"},
	]
	preset_ids = ["bell_tuner", "cathedral_watchman", "hollow_wanderer", "iron_sentinel"]


func create_preset(id: String) -> PFPreset:
	return PFSkinPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFPixelSkin2D or target is PFPixelSkeleton2D
