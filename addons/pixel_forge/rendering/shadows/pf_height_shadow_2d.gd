@tool
class_name PFHeightShadow2D
extends Node2D
## Направленная тень с учётом условной высоты объекта (колонны, бочки, монументы).
## Рисует чёткую контактную кромку (AO) и проецируемую тень вдоль sun_direction * object_height_px.

@export var footprint_size: Vector2 = Vector2(28.0, 8.0):
	set(v):
		footprint_size = Vector2(maxf(4.0, v.x), maxf(2.0, v.y))
		queue_redraw()

@export_range(4.0, 160.0, 2.0) var object_height_px: float = 36.0:
	set(v):
		object_height_px = maxf(2.0, v)
		queue_redraw()

@export var sun_direction: Vector2 = Vector2(0.55, 0.22):
	set(v):
		sun_direction = v
		queue_redraw()

@export var shadow_color: Color = Color(0.03, 0.04, 0.11, 0.54):
	set(v):
		shadow_color = v
		queue_redraw()


func _ready() -> void:
	PFGrid.apply_nearest(self)
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = unshaded
	queue_redraw()


func _draw() -> void:
	var half_w: float = PFGrid.snap_float(footprint_size.x * 0.5)
	var half_h: float = PFGrid.snap_float(footprint_size.y * 0.5)
	var proj: Vector2 = PFGrid.snap_vec2(sun_direction * object_height_px)

	var a := Vector2(-half_w, 0.0)
	var b := Vector2(half_w, 0.0)
	var c := PFGrid.snap_vec2(Vector2(half_w * 0.85, half_h) + proj)
	var d := PFGrid.snap_vec2(Vector2(-half_w * 0.85, half_h) + proj)

	draw_colored_polygon(PackedVector2Array([a, b, c, d]), shadow_color)
	# Плотный 2px контактный шов у основания опоры
	var ao_col := Color(shadow_color.r, shadow_color.g, shadow_color.b, minf(0.90, shadow_color.a * 1.35))
	draw_rect(Rect2(Vector2(-half_w, -1.0), Vector2(half_w * 2.0, 2.0)), ao_col)
