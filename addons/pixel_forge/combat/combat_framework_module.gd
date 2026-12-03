@tool
class_name PFCombatFrameworkModule
extends PFSubPlugin
## Независимый модуль 5.6: Advanced Combat Framework 2D (Pixel Forge v5.1).


func _init() -> void:
	module_id = "combat_framework"
	display_name = "5.6 Advanced Combat Framework 2D"
	category = "Combat"
	version = "5.1.0"
	stage = 5
	status = "implemented"
	description = "Универсальная модульная боевая система поверх GAS: PFCombatComponent, PFAttackDefinition, Attack Windows, Swept Hitboxes с адаптивным семплированием, PFHurtbox2D, PFHitResolver, Block/Parry/Dodge/Guard Break, Poise/Hit Reactions, Input Buffer, Combo Graph и PFProjectile2D."
	node_types = []
	preset_ids = []
