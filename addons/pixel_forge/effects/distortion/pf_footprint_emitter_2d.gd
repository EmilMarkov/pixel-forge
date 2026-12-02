@tool
class_name PFFootprintEmitter2D
extends Node2D
## Модуль Д6: Dynamic Decals — Автоматический эмиттер следов ног персонажа.
## Работает по расстоянию шага (step_distance_px) или по явному вызову stamp_footstep(),
## автоматически подбирает тип следа по влажности погоды PFWeatherController2D.

@export var decal_manager_path: NodePath = NodePath("")
@export var auto_distance_mode: bool = true
@export_range(6.0, 48.0, 1.0) var step_distance_px: float = 16.0
@export var require_wet_weather: bool = false
@export var default_kind: PFDecalManager2D.DecalKind = PFDecalManager2D.DecalKind.FOOTPRINT_WET
@export var foot_offset_y: float = 0.0

var _mgr: PFDecalManager2D = null
var _last_stamp_x: float = INF
var _step_toggle: int = 0


func _ready() -> void:
	if decal_manager_path != NodePath("") and has_node(decal_manager_path):
		_mgr = get_node(decal_manager_path) as PFDecalManager2D


func _resolve_manager() -> PFDecalManager2D:
	if _mgr != null and is_instance_valid(_mgr):
		return _mgr
	if decal_manager_path != NodePath("") and has_node(decal_manager_path):
		_mgr = get_node(decal_manager_path) as PFDecalManager2D
		return _mgr
	_mgr = PFDecalManager2D.find(get_tree())
	return _mgr


func stamp_footstep(world_pos: Vector2 = Vector2(INF, INF), facing_dir: float = 1.0, heavy: bool = false) -> void:
	var mgr: PFDecalManager2D = _resolve_manager()
	if mgr == null:
		return
	var weather: PFWeatherController2D = PFWeatherController2D.find(get_tree())
	if require_wet_weather and (weather == null or weather.current_wetness < 0.22):
		return
	var wp: Vector2 = world_pos if is_finite(world_pos.x) else (global_position + Vector2(0.0, foot_offset_y))
	var kind: PFDecalManager2D.DecalKind = PFDecalManager2D.DecalKind.CRACK_IMPACT if heavy else default_kind
	if not heavy and weather != null and weather.current_wetness >= 0.25:
		kind = PFDecalManager2D.DecalKind.FOOTPRINT_WET
	_step_toggle = 1 - _step_toggle
	var x_jit: float = -2.0 if _step_toggle == 0 else 2.0
	mgr.add_decal(wp + Vector2(x_jit, 0.0), kind, facing_dir, 1.0 if not heavy else 1.2)
	_last_stamp_x = wp.x


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or not auto_distance_mode:
		return
	var cur_x: float = global_position.x
	if not is_finite(_last_stamp_x):
		_last_stamp_x = cur_x
		return
	if absf(cur_x - _last_stamp_x) >= step_distance_px:
		stamp_footstep(global_position + Vector2(0.0, foot_offset_y), signf(cur_x - _last_stamp_x), false)
