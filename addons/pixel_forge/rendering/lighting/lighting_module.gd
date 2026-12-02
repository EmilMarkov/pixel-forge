@tool
class_name PFLightingModule
extends PFSubPlugin
## Независимый модуль 1.1: Pixel Lighting Engine.

const BASE_DIR := "res://addons/pixel_forge/rendering/lighting/"


func _init() -> void:
	module_id = "lighting"
	display_name = "1.1 Pixel Lighting Engine"
	category = "Rendering"
	version = "1.0.0"
	stage = 1
	status = "implemented"
	description = "Квантованный пиксельный свет, динамические тени, отражённый свет (bounce), мерцание и автонормали для спрайтов."
	node_types = [
		{"name": "PFLight2D", "base": "Node2D", "script": BASE_DIR + "pf_light_2d.gd", "icon": "PointLight2D"},
		{"name": "PFLightEnvironment", "base": "Node2D", "script": BASE_DIR + "pf_light_environment.gd", "icon": "CanvasModulate"},
		{"name": "PFNormalSprite2D", "base": "Sprite2D", "script": BASE_DIR + "pf_normal_sprite_2d.gd", "icon": "Sprite2D"},
		{"name": "PFShadowCaster2D", "base": "LightOccluder2D", "script": BASE_DIR + "pf_shadow_caster_2d.gd", "icon": "LightOccluder2D"},
	]
	preset_ids = ["torch_warm", "moonlight_cold", "cathedral_candle", "biolum_jade", "cyber_neon"]


func create_preset(id: String) -> PFPreset:
	return PFLightPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFLight2D
