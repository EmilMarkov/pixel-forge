@tool
class_name PFPixelSnapper
extends Node2D
## Подавляет sub-pixel дрожание (jitter) при дробном движении тела или камеры:
## компенсирует дробный остаток координат родителя / камеры так, чтобы дочерние спрайты
## всегда ложились строго на целые пиксели сетки PFGrid.

@export_range(0.5, 4.0, 0.5) var pixel_step: float = 1.0
@export var snap_parent_offset: bool = true
@export var target_path: NodePath = NodePath("")
@export var enforce_nearest_children: bool = true
@export var base_offset: Vector2 = Vector2.ZERO

var _last_remainder: Vector2 = Vector2.ZERO


func _ready() -> void:
	process_priority = 50
	if enforce_nearest_children:
		PFGrid.apply_nearest(self)
		for ch in get_children():
			if ch is CanvasItem:
				PFGrid.apply_nearest(ch as CanvasItem)
	snap_now()


func _process(_delta: float) -> void:
	snap_now()


func snap_now() -> void:
	if not is_inside_tree():
		return
	var target: Node = get_node_or_null(target_path) if target_path != NodePath("") else null
	if target is Camera2D:
		var cam: Camera2D = target as Camera2D
		var snapped_pos: Vector2 = PFGrid.snap_vec2(cam.global_position, pixel_step)
		_last_remainder = snapped_pos - cam.global_position
		cam.offset = base_offset + _last_remainder
		return

	if snap_parent_offset and get_parent() is Node2D:
		var par: Node2D = get_parent() as Node2D
		var snapped_par: Vector2 = PFGrid.snap_vec2(par.global_position, pixel_step)
		_last_remainder = snapped_par - par.global_position
		position = base_offset + _last_remainder
	else:
		var gsnapped: Vector2 = PFGrid.snap_vec2(global_position, pixel_step)
		_last_remainder = gsnapped - global_position
		global_position = gsnapped


func get_last_remainder() -> Vector2:
	return _last_remainder
