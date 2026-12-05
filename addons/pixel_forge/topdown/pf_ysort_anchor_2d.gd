@tool
class_name PFYSortAnchor2D
extends Node2D
## Top-Down 2D / 3/4 Y-Sort Foot Anchor & Ground Contact Shadow (Pixel Forge v2.0).
##
## Place at the character's/prop's ground contact point (`y_sort_enabled = true` on the parent layer).
## Draws a crisp pixel-snapped elliptical ground shadow directly underneath the anchor so entities
## never appear to float above the floor plane.

@export var draw_contact_shadow: bool = true:
	set(v):
		draw_contact_shadow = v
		queue_redraw()

@export var shadow_radius_px: Vector2 = Vector2(6.0, 3.0):
	set(v):
		shadow_radius_px = Vector2(maxf(1.0, v.x), maxf(1.0, v.y))
		queue_redraw()

@export var shadow_offset_px: Vector2 = Vector2(0.0, 1.0):
	set(v):
		shadow_offset_px = v
		queue_redraw()

@export var shadow_color: Color = Color(0.04, 0.05, 0.09, 0.42):
	set(v):
		shadow_color = v
		queue_redraw()

@export var sort_y_bias_px: float = 0.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	queue_redraw()


## Returns effective Y-sort key (useful for custom sorting or validation).
func get_sort_y() -> float:
	return global_position.y + sort_y_bias_px


func _draw() -> void:
	if not draw_contact_shadow:
		return
	var rx: int = maxi(1, int(roundf(shadow_radius_px.x)))
	var ry: int = maxi(1, int(roundf(shadow_radius_px.y)))
	var ox: int = int(roundf(shadow_offset_px.x))
	var oy: int = int(roundf(shadow_offset_px.y))
	# Pixel-perfect filled raster ellipse (no blurry smooth AA circles!)
	for dy in range(-ry, ry + 1):
		var ny: float = float(dy) / float(ry)
		var span: float = sqrt(maxf(0.0, 1.0 - ny * ny)) * float(rx)
		var half_w: int = int(floorf(span + 0.35))
		if half_w > 0:
			draw_rect(Rect2(float(ox - half_w), float(oy + dy), float(half_w * 2), 1.0), shadow_color)
