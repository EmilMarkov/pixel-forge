@tool
class_name PFSpriteAnimatorModule
extends PFSubPlugin
## Независимый модуль 2.4: Advanced Sprite Animator.

const BASE_DIR := "res://addons/pixel_forge/animation/sprite_animator/"


func _init() -> void:
	module_id = "sprite_animator"
	display_name = "2.4 Advanced Sprite Animator"
	category = "Animation"
	version = "1.0.0"
	stage = 3
	status = "implemented"
	description = "Многослойная анимация спрайтов, события кадров, сокеты крепления, Onion Skin и кривые переходов."
	node_types = [
		{"name": "PFLayeredAnimator2D", "base": "Node2D", "script": BASE_DIR + "pf_layered_animator_2d.gd", "icon": "AnimationPlayer"},
	]
	preset_ids = ["action_hero", "pixel_boss", "stealth_ninja", "npc_idle_loop"]


func create_preset(id: String) -> PFPreset:
	return PFAnimatorPreset.builtin(id)


func matches_node(target: Node) -> bool:
	return target is PFLayeredAnimator2D
