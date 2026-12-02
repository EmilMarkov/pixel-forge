@tool
class_name PFGameJuiceModule
extends PFSubPlugin
## Независимый модуль 3.2: Game Juice Engine.

const BASE_DIR := "res://addons/pixel_forge/game_feel/"


func _init() -> void:
	module_id = "game_juice"
	display_name = "3.2 Game Juice Engine"
	category = "Game Feel"
	version = "1.0.0"
	stage = 1
	status = "implemented"
	description = "Универсальная система отдачи: Pixel Screen Shake, безопасный Hit Stop, Hit Flash, Recoil, SlowMo, Punch и пульсация UI."
	node_types = [
		{"name": "PFJuiceManager", "base": "Node", "script": BASE_DIR + "pf_juice_manager.gd", "icon": "AnimationPlayer"},
		{"name": "PFJuiceCamera2D", "base": "Camera2D", "script": BASE_DIR + "pf_juice_camera_2d.gd", "icon": "Camera2D"},
	]
	preset_ids = ["light_hit", "heavy_crit", "parry_clang", "boss_finisher", "pickup_pop"]


func create_preset(id: String) -> PFPreset:
	return PFJuicePreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFJuiceManager
