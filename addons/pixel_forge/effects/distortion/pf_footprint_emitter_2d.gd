@tool
class_name PFFootprintEmitter2D
extends Node2D
## Модуль Д6: Dynamic Decals — Автоматический эмиттер следов ног персонажа (Side-View & Top-Down 2D).
## Работает по 2D-дистанции шага (step_distance_px) или по явному вызову stamp_footstep(),
## чередует левую/правую стопу перпендикулярно направлению движения в Top-Down и подбирает тип следа по погоде.

@export var decal_manager_path: NodePath = NodePath("")
@export_enum("Side-View", "Top-Down") var projection_mode: int = 0
@export var auto_distance_mode: bool = true
@export_range(6.0, 48.0, 1.0) var step_distance_px: float = 16.0
@export_range(0.0, 8.0, 0.5) var stance_half_width_px: float = 2.0
@export var require_wet_weather: bool = false
@export var default_kind: PFDecalManager2D.DecalKind = PFDecalManager2D.DecalKind.FOOTPRINT_WET
@export var foot_offset_y: float = 0.0

var _mgr: PFDecalManager2D = null
var _last_stamp_pos: Vector2 = Vector2(INF, INF)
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


func stamp_footstep(
	world_pos: Vector2 = Vector2(INF, INF),
	facing_dir: float = 1.0,
	heavy: bool = false,
	move_vec: Vector2 = Vector2.ZERO
) -> void:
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
	var side_sign: float = -1.0 if _step_toggle == 0 else 1.0
	var lateral := Vector2(side_sign * stance_half_width_px, 0.0)
	if projection_mode == 1 and move_vec.length_squared() > 0.001:
		lateral = move_vec.normalized().orthogonal() * (side_sign * stance_half_width_px)
	mgr.add_decal(wp + lateral, kind, facing_dir, 1.0 if not heavy else 1.2)
	_last_stamp_pos = wp


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or not auto_distance_mode:
		return
	var cur_pos: Vector2 = global_position + Vector2(0.0, foot_offset_y)
	if not is_finite(_last_stamp_pos.x):
		_last_stamp_pos = cur_pos
		return
	var delta_v: Vector2 = cur_pos - _last_stamp_pos
	var dist: float = delta_v.length() if projection_mode == 1 else absf(delta_v.x)
	if dist >= step_distance_px:
		var fsign: float = signf(delta_v.x) if absf(delta_v.x) > 0.05 else 1.0
		stamp_footstep(cur_pos, fsign, false, delta_v)
