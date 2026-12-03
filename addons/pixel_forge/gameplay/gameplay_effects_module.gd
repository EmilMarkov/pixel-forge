@tool
class_name PFGameplayEffectsModule
extends PFSubPlugin
## Независимый модуль 5.2: Gameplay Effects Engine.

const BASE_DIR := "res://addons/pixel_forge/gameplay/effects/"


func _init() -> void:
	module_id = "gameplay_effects"
	display_name = "5.2 Gameplay Effects Engine"
	category = "Gameplay"
	version = "5.0.0"
	stage = 5
	status = "implemented"
	description = "Instant / Duration / Infinite эффекты, game-time периодические тики, 6 политик стакинга и расширяемые PFEffectExecution."
	node_types = []
	preset_ids = []
