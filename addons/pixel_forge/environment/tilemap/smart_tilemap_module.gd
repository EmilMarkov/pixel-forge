@tool
class_name PFSmartTileMapModule
extends PFSubPlugin
## Независимый модуль Д8: Smart TileMap.

const BASE_DIR := "res://addons/pixel_forge/environment/tilemap/"


func _init() -> void:
	module_id = "smart_tilemap"
	display_name = "Smart TileMap"
	category = "Environment"
	version = "1.0.0"
	stage = 5
	status = "implemented"
	description = "Автоматическая детализация тайлов TileMapLayer и процедурного рельефа: трещины, мох по кромкам, галька, заклёпки и потёки."
	node_types = [
		{"name": "PFSmartTileDecorator", "base": "Node2D", "script": BASE_DIR + "pf_smart_tile_decorator.gd", "icon": "TileMapLayer"},
	]
	preset_ids = ["harbor_masonry", "cathedral_ruins", "mossy_cavern", "wooden_docks"]


func create_preset(id: String) -> PFPreset:
	return PFSmartTilePreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFSmartTileDecorator
