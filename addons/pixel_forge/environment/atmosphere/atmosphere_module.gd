@tool
class_name PFAtmosphereModule
extends PFSubPlugin
## Независимый модуль 1.3: Atmospheric Engine 2D.

const BASE_DIR := "res://addons/pixel_forge/environment/atmosphere/"


func _init() -> void:
	module_id = "atmosphere"
	display_name = "1.3 Atmospheric Engine 2D"
	category = "Environment"
	version = "1.0.0"
	stage = 2
	status = "implemented"
	description = "2D квантованный объёмный туман, лучи света (God Rays), взвешенная пыль, тени облаков и воздушная перспектива."
	node_types = [
		{"name": "PFAtmosphere2D", "base": "Node2D", "script": BASE_DIR + "pf_atmosphere_2d.gd", "icon": "WorldEnvironment"},
		{"name": "PFVolumetricFog2D", "base": "Node2D", "script": BASE_DIR + "pf_volumetric_fog_2d.gd", "icon": "FogVolume"},
		{"name": "PFLightShaft2D", "base": "Node2D", "script": BASE_DIR + "pf_light_shaft_2d.gd", "icon": "SpotLight3D"},
	]
	preset_ids = ["moonlit_fog", "cathedral_dust", "swamp_miasma", "sunlit_glade", "ash_storm"]


func create_preset(id: String) -> PFPreset:
	return PFAtmospherePreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFAtmosphere2D or target is PFVolumetricFog2D or target is PFLightShaft2D
