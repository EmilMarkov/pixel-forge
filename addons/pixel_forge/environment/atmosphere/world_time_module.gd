@tool
class_name PFWorldTimeModule
extends PFSubPlugin
## Независимый модуль 4.4: Dynamic World Time.

const BASE_DIR := "res://addons/pixel_forge/environment/atmosphere/"


func _init() -> void:
	module_id = "world_time"
	display_name = "4.4 Dynamic World Time"
	category = "Environment"
	version = "1.0.0"
	stage = 4
	status = "implemented"
	description = "24-часовая смена дня и ночи: градиенты неба, орбита солнца/луны, поворот теней PFDropShadow2D и автовключение фонарей PFLight2D."
	node_types = [
		{"name": "PFWorldClock2D", "base": "Node2D", "script": BASE_DIR + "pf_world_clock_2d.gd", "icon": "Timer"},
	]
	preset_ids = [
		"moonlit_bell_night",
		"midnight_vigil",
		"golden_dawn",
		"clear_noon",
		"crimson_dusk",
	]


func create_preset(id: String) -> PFPreset:
	return PFWorldTimePreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFWorldClock2D
