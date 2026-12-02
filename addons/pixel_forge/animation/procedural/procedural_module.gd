@tool
class_name PFProceduralModule
extends PFSubPlugin
## Независимый модуль 2.1: Procedural Animation Engine.

const BASE_DIR := "res://addons/pixel_forge/animation/procedural/"


func _init() -> void:
	module_id = "procedural_anim"
	display_name = "2.1 Procedural Animation Engine"
	category = "Animation"
	version = "1.0.0"
	stage = 1
	status = "implemented"
	description = "Процедурное дополнение любых 2D-спрайтов: инерция, Squash & Stretch, дыхание, наклон, покачивание и удары."
	node_types = [
		{"name": "PFProceduralRig2D", "base": "Node2D", "script": BASE_DIR + "pf_procedural_rig_2d.gd", "icon": "Skeleton2D"},
	]
	preset_ids = ["snappy_platformer", "heavy_knight", "bouncy_slime", "ghost_float", "samurai_poise"]


func create_preset(id: String) -> PFPreset:
	return PFProceduralPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFProceduralRig2D
