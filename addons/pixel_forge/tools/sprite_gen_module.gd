@tool
class_name PFSpriteGenModule
extends PFSubPlugin
## Независимый модуль Д12: Sprite Generator.

const BASE_DIR := "res://addons/pixel_forge/tools/"


func _init() -> void:
	module_id = "sprite_gen"
	display_name = "Sprite Generator"
	category = "Tools"
	version = "1.0.0"
	stage = 5
	status = "implemented"
	description = "Генерация вспомогательных текстур, масок контура/вспышек/свечения, дизер-паттернов, palette swap и цветовых вариаций спрайтов."
	node_types = [
		{"name": "PFSpriteMaskTool", "base": "Node", "script": BASE_DIR + "pf_sprite_mask_tool.gd", "icon": "ImageTexture"},
	]
	preset_ids = ["crimson_variant", "jade_spectral", "golden_relic", "corrupted_void"]


func create_preset(id: String) -> PFPreset:
	return PFSpriteGenPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFSpriteMaskTool
