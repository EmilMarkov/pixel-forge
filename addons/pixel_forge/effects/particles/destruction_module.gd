@tool
class_name PFDestructionModule
extends PFSubPlugin
## Независимый модуль Д7: Destruction 2D.

const BASE_DIR := "res://addons/pixel_forge/effects/particles/"


func _init() -> void:
	module_id = "destruction"
	display_name = "Destruction 2D"
	category = "Effects"
	version = "1.0.0"
	stage = 5
	status = "implemented"
	description = "Разрушаемые декорации с нарезкой реальной текстуры на физические пиксельные осколки, отскоком от рельефа, трещинами и декалями обломков."
	node_types = [
		{"name": "PFDestructible2D", "base": "Node2D", "script": BASE_DIR + "pf_destructible_2d.gd", "icon": "RigidBody2D"},
	]
	preset_ids = ["wooden_crate", "stone_urn", "resonant_glass"]


func create_preset(id: String) -> PFPreset:
	return PFDestructionPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFDestructible2D
