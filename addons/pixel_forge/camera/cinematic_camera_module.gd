@tool
class_name PFCinematicCameraModule
extends PFSubPlugin
## Независимый модуль Д4: Cinematic Camera 2D.

const BASE_DIR := "res://addons/pixel_forge/camera/"


func _init() -> void:
	module_id = "cinematic_cam"
	display_name = "Cinematic Camera 2D"
	category = "Camera"
	version = "1.0.0"
	stage = 5
	status = "implemented"
	description = "Инерция, мёртвая зона, плавный зум, фокусировка на нескольких целях, зоны PFCameraZone2D и кинематографические переходы с letterbox."
	node_types = [
		{"name": "PFCinematicCamera2D", "base": "Camera2D", "script": BASE_DIR + "pf_cinematic_camera_2d.gd", "icon": "Camera2D"},
		{"name": "PFCameraZone2D", "base": "Node2D", "script": BASE_DIR + "pf_camera_zone_2d.gd", "icon": "ReferenceRect"},
	]
	preset_ids = ["exploration_glide", "action_tight", "boss_arena", "cutscene_closeup"]


func create_preset(id: String) -> PFPreset:
	return PFCinematicCameraPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFCinematicCamera2D
