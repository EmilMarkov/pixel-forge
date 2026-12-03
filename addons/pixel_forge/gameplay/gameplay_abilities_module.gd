@tool
class_name PFGameplayAbilitiesModule
extends PFSubPlugin
## Независимый модуль 5.3: Gameplay Ability System & Ability Tasks.

const BASE_DIR := "res://addons/pixel_forge/gameplay/abilities/"


func _init() -> void:
	module_id = "gameplay_abilities"
	display_name = "5.3 Gameplay Ability System"
	category = "Gameplay"
	version = "5.0.0"
	stage = 5
	status = "implemented"
	description = "PFAbilitySystemComponent, жизненный цикл способностей, атомарный Commit/Cooldown, Ability Tasks и композиторы (Sequence/Parallel/Race/Branch/Timeout)."
	node_types = [
		{"name": "PFAbilitySystemComponent", "base": "Node", "script": BASE_DIR + "pf_ability_system_component.gd", "icon": "Node"},
	]
	preset_ids = []


func matches_node(target: Node) -> bool:
	return target is PFAbilitySystemComponent
