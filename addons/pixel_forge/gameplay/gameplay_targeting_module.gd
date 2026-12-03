@tool
class_name PFGameplayTargetingModule
extends PFSubPlugin
## Независимый модуль 5.4: 2D Targeting & Spatial Queries.


func _init() -> void:
	module_id = "gameplay_targeting"
	display_name = "5.4 2D Targeting System"
	category = "Gameplay"
	version = "5.0.0"
	stage = 5
	status = "implemented"
	description = "PFTargetingQuery2D и PFTargetData2D поверх PhysicsDirectSpaceState2D: Radius, Rect, Cone, Line, Raycast, Area2D, Line of Sight и дедупликация."
	node_types = []
	preset_ids = []
