@tool
class_name PFLightEnvironment
extends Node2D
## Глобальный контроллер освещения сцены Pixel Forge:
## управляет CanvasModulate и синхронизирует все узлы PFLight2D в сцене по пресетам атмосферы.

@export_enum("custom", "moonlit_keep", "warm_tavern", "deep_cavern", "cyber_alley", "dawn_mist") var mood: String = "moonlit_keep":
	set(v):
		mood = v
		if v != "custom":
			_apply_mood(v)

@export var ambient_color: Color = Color("#465070"):
	set(v):
		ambient_color = v
		_sync()

@export_range(0.0, 3.0, 0.05) var global_energy_mult: float = 1.0:
	set(v):
		global_energy_mult = v
		_sync()

@export_range(0.0, 2.5, 0.05) var bounce_light_mult: float = 1.0:
	set(v):
		bounce_light_mult = v
		_sync()

var _modulate: CanvasModulate = null


func _ready() -> void:
	_ensure_modulate()
	if mood != "custom":
		_apply_mood(mood)
	else:
		_sync()


func _apply_mood(m: String) -> void:
	match m:
		"moonlit_keep":
			ambient_color = Color("#444c6e")
			global_energy_mult = 1.05
			bounce_light_mult = 1.05
		"warm_tavern":
			ambient_color = Color("#543f38")
			global_energy_mult = 1.15
			bounce_light_mult = 1.25
		"deep_cavern":
			ambient_color = Color("#1e2436")
			global_energy_mult = 1.25
			bounce_light_mult = 1.15
		"cyber_alley":
			ambient_color = Color("#262140")
			global_energy_mult = 1.20
			bounce_light_mult = 1.35
		"dawn_mist":
			ambient_color = Color("#6f7a96")
			global_energy_mult = 0.85
			bounce_light_mult = 0.90
	_sync()


func _ensure_modulate() -> void:
	if _modulate == null or not is_instance_valid(_modulate):
		_modulate = get_node_or_null("SceneCanvasModulate") as CanvasModulate
	if _modulate == null:
		_modulate = CanvasModulate.new()
		_modulate.name = "SceneCanvasModulate"
		add_child(_modulate)


func _sync() -> void:
	_ensure_modulate()
	if _modulate != null:
		_modulate.color = ambient_color
	if is_inside_tree():
		for node in get_tree().get_nodes_in_group(&"pf_lights"):
			if node is PFLight2D:
				(node as PFLight2D).apply_environment_multipliers(global_energy_mult, bounce_light_mult)
