@tool
class_name PFGameplayCuesModule
extends PFSubPlugin
## Независимый модуль 5.5: Gameplay Cues & Live Debugger.

const BASE_DIR := "res://addons/pixel_forge/gameplay/cues/"


func _init() -> void:
	module_id = "gameplay_cues"
	display_name = "5.5 Gameplay Cues & Debugger"
	category = "Gameplay"
	version = "5.0.0"
	stage = 5
	status = "implemented"
	description = "PFGameplayCueManager с привязкой к Visual Sockets, Presentation Scoping, интеграцией с VFX/Light/Audio/Camera и живым отладчиком PFGameplayDebugger."
	node_types = [
		{"name": "PFGameplayCueManager", "base": "Node", "script": BASE_DIR + "pf_gameplay_cue_manager.gd", "icon": "GPUParticles2D"},
	]
	preset_ids = []


func matches_node(target: Node) -> bool:
	return target is PFGameplayCueManager
