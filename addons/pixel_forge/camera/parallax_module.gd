@tool
class_name PFParallaxModule
extends PFSubPlugin
## Независимый модуль Д5: Advanced Parallax.

const BASE_DIR := "res://addons/pixel_forge/camera/"


func _init() -> void:
	module_id = "parallax"
	display_name = "Advanced Parallax"
	category = "Camera"
	version = "1.0.0"
	stage = 5
	status = "implemented"
	description = "Многослойные фоны с псевдоглубиной (depth_factor), автоматической воздушной перспективой, автодрейфом и pixel-snap."
	node_types = [
		{"name": "PFParallaxRig2D", "base": "Node2D", "script": BASE_DIR + "pf_parallax_rig_2d.gd", "icon": "ParallaxBackground"},
		{"name": "PFParallaxLayer2D", "base": "Node2D", "script": BASE_DIR + "pf_parallax_layer_2d.gd", "icon": "ParallaxLayer"},
	]
	preset_ids = ["harbor_night_depth", "cathedral_vault", "amber_sunset_ridge", "misty_forest"]


func create_preset(id: String) -> PFPreset:
	return PFParallaxPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFParallaxRig2D
