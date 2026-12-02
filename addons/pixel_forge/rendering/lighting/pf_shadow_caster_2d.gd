@tool
class_name PFShadowCaster2D
extends LightOccluder2D
## Динамический пиксельный отбрасыватель теней (LightOccluder2D с целочисленным прямоугольником или автоподгонкой).

@export var box_size: Vector2i = Vector2i(16, 32):
	set(v):
		box_size = Vector2i(maxi(2, v.x), maxi(2, v.y))
		rebuild_occluder()

@export var box_offset: Vector2i = Vector2i.ZERO:
	set(v):
		box_offset = v
		rebuild_occluder()

@export var auto_fit_parent_sprite: bool = false:
	set(v):
		auto_fit_parent_sprite = v
		rebuild_occluder()

@export_flags_2d_render var shadow_cull_mask: int = 1:
	set(v):
		shadow_cull_mask = v
		occluder_light_mask = v


func _ready() -> void:
	occluder_light_mask = shadow_cull_mask
	rebuild_occluder()


func rebuild_occluder() -> void:
	var sz := Vector2(float(box_size.x), float(box_size.y))
	var off := Vector2(float(box_offset.x), float(box_offset.y))

	if auto_fit_parent_sprite and get_parent() is Sprite2D:
		var sp: Sprite2D = get_parent() as Sprite2D
		if sp.texture != null:
			var tsz: Vector2 = sp.texture.get_size()
			sz = PFGrid.snap_vec2(tsz)
			off = PFGrid.snap_vec2(sp.offset + tsz * 0.5) if not sp.centered else Vector2.ZERO

	var hw: float = sz.x * 0.5
	var hh: float = sz.y * 0.5
	var poly := OccluderPolygon2D.new()
	poly.closed = true
	poly.cull_mode = OccluderPolygon2D.CULL_DISABLED
	poly.polygon = PackedVector2Array([
		off + Vector2(-hw, -hh),
		off + Vector2(hw, -hh),
		off + Vector2(hw, hh),
		off + Vector2(-hw, hh),
	])
	occluder = poly
	occluder_light_mask = shadow_cull_mask
	queue_redraw()


func _draw() -> void:
	if not Engine.is_editor_hint() or occluder == null:
		return
	var pts: PackedVector2Array = occluder.polygon
	if pts.size() >= 3:
		draw_colored_polygon(pts, Color(0.15, 0.1, 0.3, 0.2))
		for i in pts.size():
			draw_line(pts[i], pts[(i + 1) % pts.size()], Color("#b399ff"), 1.0)
