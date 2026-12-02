@tool
class_name PFClothCurtain2D
extends PFClothBanner2D
## Дверная или оконная бархатная занавеска с декоративными кольцами карниза
## и выраженными вертикальными складками.


func _init() -> void:
	preset_name = "velvet_curtain"
	swallowtail_cut = false
	cloth_size = Vector2(28.0, 56.0)
	cloth_color = Color("#6e2442")
	shade_color = Color("#3b1024")
	highlight_color = Color("#9e3e63")
	accent_color = Color("#e0b258")


func _draw() -> void:
	super._draw()
	if _pos.size() != grid_cols * grid_rows:
		return
	# Кольца подвеса на карнизе поверх верхнего края ткани
	for c in grid_cols:
		var top_p: Vector2 = PFGrid.snap_vec2(to_local(_pos[c]))
		PFDrawUtil.draw_pixel_circle(self, top_p + Vector2(0.0, -1.0), 1, accent_color, outline_color)
