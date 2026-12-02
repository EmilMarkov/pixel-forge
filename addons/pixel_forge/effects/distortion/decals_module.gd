@tool
class_name PFDecalsModule
extends PFSubPlugin
## Независимый модуль Д6: Dynamic Decals.

const BASE_DIR := "res://addons/pixel_forge/effects/distortion/"


func _init() -> void:
	module_id = "decals"
	display_name = "Dynamic Decals"
	category = "Effects"
	version = "1.0.0"
	stage = 5
	status = "implemented"
	description = "Пиксельные следы ног, грязь, трещины от ударов, ожоги и руны на кольцевом пуле со ступенчатым растворением и связкой с погодой."
	node_types = [
		{"name": "PFDecalManager2D", "base": "Node2D", "script": BASE_DIR + "pf_decal_manager_2d.gd", "icon": "Decal"},
		{"name": "PFFootprintEmitter2D", "base": "Node2D", "script": BASE_DIR + "pf_footprint_emitter_2d.gd", "icon": "Marker2D"},
	]
	preset_ids = ["wet_harbor_stone", "cathedral_battlefield", "muddy_forest"]


func create_preset(id: String) -> PFPreset:
	return PFDecalPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFDecalManager2D
