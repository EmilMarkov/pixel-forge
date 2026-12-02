@tool
class_name PFOccludedAudio2D
extends Node2D
## Модуль Д11: Spatial Audio 2D — Пространственный источник звука с окклюзией за препятствиями:
## - Рассчитывает дистанционное затухание и окклюзию (по Physics2D-рейкасту ИЛИ списку стен occlusion_walls);
## - Автоматически применяет акустическую зону PFAcousticZone2D (реверберацию + low-pass за стенами);
## - Поддерживает воспроизведение любого AudioStream через встроенный AudioStreamPlayer2D на шине PF_Spatial.

@export var listener_path: NodePath = NodePath("")
@export_range(40.0, 1200.0, 10.0) var max_distance_px: float = 420.0
@export_range(0.0, 24.0, 0.5) var occlusion_attenuation_db: float = 10.5
@export var use_physics_raycast: bool = true
@export_flags_2d_physics var occlusion_collision_mask: int = 1
@export var occlusion_walls: Array[Rect2] = []
@export var base_volume_db: float = -4.0

var _listener: Node2D = null
var _player: AudioStreamPlayer2D = null
var _last_metrics: Dictionary = {}


func _ready() -> void:
	if not Engine.is_editor_hint():
		PFAcousticZone2D.ensure_spatial_bus()
		_ensure_player()
	if listener_path != NodePath("") and has_node(listener_path):
		_listener = get_node(listener_path) as Node2D


func _ensure_player() -> void:
	if _player != null and is_instance_valid(_player):
		return
	_player = AudioStreamPlayer2D.new()
	_player.name = "_SpatialPlayer2D"
	_player.bus = PFAcousticZone2D.SPATIAL_BUS_NAME
	_player.max_distance = max_distance_px
	add_child(_player)


func set_listener(node: Node2D) -> void:
	_listener = node


func add_occlusion_wall(rect_world: Rect2) -> void:
	occlusion_walls.append(rect_world)


func evaluate_acoustics(listener_world: Vector2 = Vector2(INF, INF)) -> Dictionary:
	var lpos: Vector2 = listener_world
	if not is_finite(lpos.x):
		if _listener != null and is_instance_valid(_listener):
			lpos = _listener.global_position
		else:
			lpos = global_position

	var src: Vector2 = global_position
	var dist: float = src.distance_to(lpos)
	var dist_norm: float = clampf(dist / maxf(1.0, max_distance_px), 0.0, 1.0)
	var occ: float = _compute_occlusion(src, lpos)

	var zone: PFAcousticZone2D = PFAcousticZone2D.find_zone_at(get_tree(), lpos)
	var z_info: Dictionary = {"zone_name": "Default", "reverb_wet": 0.12, "reverb_room_size": 0.4, "cutoff_hz": lerpf(16500.0, 900.0, occ)}
	if zone != null:
		z_info = zone.apply_to_spatial_bus(occ)

	var dist_db: float = -dist_norm * dist_norm * 18.0
	var occ_db: float = -occ * occlusion_attenuation_db
	var eff_db: float = base_volume_db + dist_db + occ_db
	var pan: float = clampf((src.x - lpos.x) / maxf(40.0, max_distance_px * 0.5), -1.0, 1.0)

	_last_metrics = {
		"distance": dist,
		"occlusion": occ,
		"pan": pan,
		"effective_db": eff_db,
		"zone_name": String(z_info["zone_name"]),
		"reverb_wet": float(z_info["reverb_wet"]),
		"cutoff_hz": float(z_info["cutoff_hz"]),
	}
	return _last_metrics


func play_stream(stream: AudioStream, extra_db: float = 0.0, pitch: float = 1.0) -> Dictionary:
	var m: Dictionary = evaluate_acoustics()
	if not Engine.is_editor_hint() and stream != null:
		_ensure_player()
		_player.stream = stream
		_player.volume_db = float(m["effective_db"]) + extra_db
		_player.pitch_scale = maxf(0.1, pitch)
		_player.max_distance = max_distance_px
		_player.play()
	return m


func get_last_metrics() -> Dictionary:
	return _last_metrics


func _compute_occlusion(a: Vector2, b: Vector2) -> float:
	var hits: int = 0
	# 1. Проверка списка прямоугольных препятствий (работает всегда, даже без PhysicsBody2D!)
	for r in occlusion_walls:
		if _segment_intersects_rect(a, b, r):
			hits += 1

	# 2. Опциональный Physics2D рейкаст для проектов с StaticBody2D / TileMap коллизиями
	if hits == 0 and use_physics_raycast and is_inside_tree() and get_world_2d() != null:
		var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
		if space != null:
			var q := PhysicsRayQueryParameters2D.create(a, b, occlusion_collision_mask)
			var res: Dictionary = space.intersect_ray(q)
			if not res.is_empty():
				hits += 1

	return clampf(float(hits) * 0.72, 0.0, 1.0)


func _segment_intersects_rect(a: Vector2, b: Vector2, r: Rect2) -> bool:
	if r.has_point(a) or r.has_point(b):
		return true
	var p0 := r.position
	var p1 := Vector2(r.end.x, r.position.y)
	var p2 := r.end
	var p3 := Vector2(r.position.x, r.end.y)
	return (
		Geometry2D.segment_intersects_segment(a, b, p0, p1) != null
		or Geometry2D.segment_intersects_segment(a, b, p1, p2) != null
		or Geometry2D.segment_intersects_segment(a, b, p2, p3) != null
		or Geometry2D.segment_intersects_segment(a, b, p3, p0) != null
	)
