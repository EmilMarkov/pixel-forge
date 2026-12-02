@tool
class_name PFIKModule
extends PFSubPlugin
## Независимый модуль 2.2: Pixel IK System.

const BASE_DIR := "res://addons/pixel_forge/animation/inverse_kinematics/"


func _init() -> void:
	module_id = "pixel_ik"
	display_name = "2.2 Pixel IK System"
	category = "Animation"
	version = "1.0.0"
	stage = 3
	status = "implemented"
	description = "Обратная кинематика в пиксельной сетке: 2-костные руки/ноги, шаг по рельефу, взгляд головы и многоногие существа."
	node_types = [
		{"name": "PFIKSolver2D", "base": "Node2D", "script": BASE_DIR + "pf_ik_solver_2d.gd", "icon": "Skeleton2D"},
		{"name": "PFFootStepper2D", "base": "Node2D", "script": BASE_DIR + "pf_foot_stepper_2d.gd", "icon": "Skeleton2D"},
		{"name": "PFHeadLook2D", "base": "Node2D", "script": BASE_DIR + "pf_head_look_2d.gd", "icon": "Node2D"},
		{"name": "PFMultiLegCreature2D", "base": "Node2D", "script": BASE_DIR + "pf_multi_leg_creature_2d.gd", "icon": "Skeleton2D"},
	]
	preset_ids = ["biped_walker", "heavy_mech", "spider_crawler", "centipede_stalker", "agile_archer"]


func create_preset(id: String) -> PFPreset:
	return PFIKPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return (
		target is PFIKSolver2D
		or target is PFFootStepper2D
		or target is PFHeadLook2D
		or target is PFMultiLegCreature2D
	)
