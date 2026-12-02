@tool
class_name PFPostProcessingModule
extends PFSubPlugin
## Независимый модуль 1.4: Pixel Post Processing.

const BASE_DIR := "res://addons/pixel_forge/rendering/post_processing/"


func _init() -> void:
	module_id = "post_processing"
	display_name = "1.4 Pixel Post Processing"
	category = "Rendering"
	version = "1.0.0"
	stage = 2
	status = "implemented"
	description = "Пиксельный Bloom, цветокоррекция, Bayer 4x4 дизеринг, LUT-палитры, виньетка, искажения и Ч/Б аудит силуэтов."
	node_types = [
		{"name": "PFPostProcessLayer", "base": "CanvasLayer", "script": BASE_DIR + "pf_post_process_layer.gd", "icon": "CanvasLayer"},
	]
	preset_ids = ["industrial_night", "gameboy_4color", "blood_moon", "warm_amber", "crt_clean", "grayscale_audit"]


func create_preset(id: String) -> PFPreset:
	return PFPostPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFPostProcessLayer
