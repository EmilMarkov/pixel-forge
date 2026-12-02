@tool
class_name PFFluidSimModule
extends PFSubPlugin
## Независимый модуль Д9: Pixel Fluid Simulation.

const BASE_DIR := "res://addons/pixel_forge/effects/distortion/"


func _init() -> void:
	module_id = "fluid_sim"
	display_name = "Pixel Fluid Simulation"
	category = "Effects"
	version = "1.0.0"
	stage = 5
	status = "implemented"
	description = "Стилизованная 2D-симуляция дыма, пара и газов в пиксельной сетке (Stable Fluids с вихрями, Bayer-дизерингом и реакцией на персонажей)."
	node_types = [
		{"name": "PFGridFluid2D", "base": "Node2D", "script": BASE_DIR + "pf_grid_fluid_2d.gd", "icon": "FogVolume"},
	]
	preset_ids = ["incense_smoke", "arcane_jade_mist", "boiler_steam", "crimson_miasma"]


func create_preset(id: String) -> PFPreset:
	return PFFluidPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFGridFluid2D
