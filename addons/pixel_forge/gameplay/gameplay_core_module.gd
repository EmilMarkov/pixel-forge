@tool
class_name PFGameplayCoreModule
extends PFSubPlugin
## Независимый модуль 5.1: Gameplay Tags, Attributes & Events Foundation.

const BASE_DIR := "res://addons/pixel_forge/gameplay/"


func _init() -> void:
	module_id = "gameplay_core"
	display_name = "5.1 Gameplay Tags & Attributes"
	category = "Gameplay"
	version = "5.0.0"
	stage = 5
	status = "implemented"
	description = "Иерархические Gameplay Tags с Reference Counting, PFAttributeSet с детерминированным конвейером модификаторов, PFGameplayContext и PFGameplayEvent."
	node_types = []
	preset_ids = []
