@tool
class_name PFCameraZone2D
extends Node2D
## Зона кинематографической камеры (Cinematic Camera 2D):
## Когда цель камеры входит в zone_rect, PFCinematicCamera2D плавно смещает фокус,
## меняет зум, применяет смещение/блокировку осей и (опционально) включает letterbox-полосы.

@export var zone_rect: Rect2 = Rect2(-80.0, -64.0, 160.0, 128.0):
	set(v):
		zone_rect = v
		queue_redraw()

@export_range(0.5, 2.5, 0.05) var zone_zoom: float = 1.08
@export var focus_offset: Vector2 = Vector2(0.0, -14.0)
@export var lock_focus_world: bool = false
@export var lock_point_local: Vector2 = Vector2.ZERO
@export_range(0.0, 40.0, 2.0) var letterbox_px: float = 0.0
@export var priority: int = 1
@export var enabled: bool = true
@export var debug_color: Color = Color(0.45, 0.88, 0.96, 0.65)


func _ready() -> void:
	if not is_in_group(&"pf_camera_zones"):
		add_to_group(&"pf_camera_zones")
	queue_redraw()


func contains_world_point(world_pos: Vector2) -> bool:
	if not enabled:
		return false
	var lp: Vector2 = to_local(world_pos)
	return zone_rect.has_point(lp)


func get_world_focus_point(target_world: Vector2) -> Vector2:
	if lock_focus_world:
		return to_global(lock_point_local) + focus_offset
	return target_world + focus_offset


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	draw_rect(zone_rect, Color(debug_color.r, debug_color.g, debug_color.b, 0.10), true)
	draw_rect(zone_rect, debug_color, false, 1.0)
	if lock_focus_world:
		draw_circle(lock_point_local, 3.0, debug_color)
