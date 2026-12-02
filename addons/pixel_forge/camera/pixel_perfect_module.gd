@tool
class_name PFPixelPerfectModule
extends PFSubPlugin
## Дополнительный модуль: Pixel Perfect Renderer.

const BASE_DIR := "res://addons/pixel_forge/camera/"


func _init() -> void:
	module_id = "pixel_perfect"
	display_name = "Pixel Perfect Renderer"
	category = "Camera"
	version = "1.0.0"
	stage = 2
	status = "implemented"
	description = "Целочисленное масштабирование (480×270 / 320×180), единая пиксельная сетка и устранение дрожания."
	node_types = [
		{"name": "PFPixelViewport", "base": "Node", "script": BASE_DIR + "pf_pixel_viewport.gd", "icon": "Viewport"},
		{"name": "PFPixelSnapper", "base": "Node2D", "script": BASE_DIR + "pf_pixel_snapper.gd", "icon": "Node2D"},
	]
	preset_ids = ["hd_pixel_480x270", "retro_320x180", "classic_256x144", "gba_240x160"]


func create_preset(id: String) -> PFPreset:
	return PFPixelPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFPixelViewport or target is PFPixelSnapper
