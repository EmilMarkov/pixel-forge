@tool
class_name PFWaterModule
extends PFSubPlugin
## Независимый модуль 4.3: Pixel Water Engine.

const BASE_DIR := "res://addons/pixel_forge/environment/water/"


func _init() -> void:
	module_id = "water_engine"
	display_name = "4.3 Pixel Water Engine"
	category = "Environment"
	version = "1.0.0"
	stage = 4
	status = "implemented"
	description = "1D симуляция волн от движения и дождя, брызги, пена, круги на воде, квантованное преломление, каустики, пузырьки и водопады."
	node_types = [
		{"name": "PFWaterBody2D", "base": "Node2D", "script": BASE_DIR + "pf_water_body_2d.gd", "icon": "Polygon2D"},
		{"name": "PFWaterfall2D", "base": "Node2D", "script": BASE_DIR + "pf_waterfall_2d.gd", "icon": "GPUParticles2D"},
	]
	preset_ids = [
		"harbor_canal",
		"clear_mountain_pool",
		"underground_cistern",
		"mire_bog",
	]


func create_preset(id: String) -> PFPreset:
	return PFWaterPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFWaterBody2D or target is PFWaterfall2D
