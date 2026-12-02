@tool
class_name PFSkinningModule
extends PFSubPlugin
## Флагманский независимый модуль 2.0: Hybrid Pixel Animation & Skinning System (v3.0).

const BASE_DIR := "res://addons/pixel_forge/animation/skinning/"


func _init() -> void:
	module_id = "pixel_skinning"
	display_name = "2.0 Hybrid Pixel Skinning"
	category = "Animation"
	version = "3.0.0"
	stage = 3
	status = "implemented"
	description = "Единый 15-этапный гибридный конвейер, 25+ художественных клипов, Contact IK & Foot Locking, Sprite Parts / Angle Atlas / Full Frame Override и диагностика."
	node_types = [
		{"name": "PFAnimationController2D", "base": "Node2D", "script": BASE_DIR + "pf_animation_controller_2d.gd", "icon": "AnimationTree"},
		{"name": "PFPixelSkin2D", "base": "Node2D", "script": BASE_DIR + "pf_pixel_skin_2d.gd", "icon": "Skeleton2D"},
		{"name": "PFPixelSkeleton2D", "base": "Node2D", "script": BASE_DIR + "pf_pixel_skeleton_2d.gd", "icon": "Bone2D"},
	]
	preset_ids = ["bell_tuner", "cathedral_watchman", "hollow_wanderer", "iron_sentinel"]


func create_preset(id: String) -> PFPreset:
	return PFSkinPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return (
		target is PFAnimationController2D
		or target is PFPixelSkin2D
		or target is PFPixelSkeleton2D
	)
