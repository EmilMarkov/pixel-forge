@tool
class_name PFTrailsModule
extends PFSubPlugin
## Независимый модуль 3.3: Advanced Trails 2D.

const BASE_DIR := "res://addons/pixel_forge/effects/trails/"


func _init() -> void:
	module_id = "trails_2d"
	display_name = "3.3 Advanced Trails 2D"
	category = "Effects"
	version = "1.0.0"
	stage = 4
	status = "implemented"
	description = "Пиксельные afterimage-призраки (для PFLayeredAnimator2D, Sprite2D и AnimatedSprite2D), оружейные и энергетические шлейфы с градиентом и Bayer-растворением."
	node_types = [
		{"name": "PFAfterimageEmitter2D", "base": "Node2D", "script": BASE_DIR + "pf_afterimage_emitter_2d.gd", "icon": "Sprite2D"},
		{"name": "PFMotionTrail2D", "base": "Node2D", "script": BASE_DIR + "pf_motion_trail_2d.gd", "icon": "Line2D"},
	]
	preset_ids = [
		"jade_dash_ghost",
		"crimson_blood_echo",
		"golden_resonance_arc",
		"shadow_blade_ribbon",
		"comet_energy_tail",
	]


func create_preset(id: String) -> PFPreset:
	return PFTrailPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFAfterimageEmitter2D or target is PFMotionTrail2D
