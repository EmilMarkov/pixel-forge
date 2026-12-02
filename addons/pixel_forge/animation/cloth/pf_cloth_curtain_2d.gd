@tool
class_name PFClothCurtain2D
extends PFClothBanner2D
## Дверная или оконная мягкая бархатная занавеска с плавными вертикальными складками
## драпировки, естественным маятниковым возвратом после прохода героя и золотыми кольцами карниза.


func _init() -> void:
	preset_name = "velvet_curtain"
	swallowtail_cut = false
	grid_cols = 6
	grid_rows = 12
	gravity = Vector2(0.0, 520.0)
	damping = 0.966
	constraint_iterations = 4
	shear_stiffness = 0.04
	bend_stiffness = 0.03
	cloth_size = Vector2(28.0, 56.0)
	cloth_color = Color("#6e2442")
	shade_color = Color("#3b1024")
	highlight_color = Color("#9e3e63")
	accent_color = Color("#e0b258")


func _draw() -> void:
	super._draw()
	var src_pts: PackedVector2Array = get_render_points_world()
	if src_pts.size() != grid_cols * grid_rows:
		return
	# Мягкие вертикальные линии драпировки внутри бархатного полотна (следует за изгибом ткани!)
	for c in range(1, grid_cols - 1):
		var fold_col: Color = shade_color if (c % 2 == 1) else highlight_color
		fold_col.a = 0.34 if (c % 2 == 1) else 0.24
		for r in range(grid_rows - 1):
			var a: Vector2 = to_local(src_pts[r * grid_cols + c])
			var b: Vector2 = to_local(src_pts[(r + 1) * grid_cols + c])
			draw_line(a, b, fold_col, 1.0)
	# Кольца подвеса на карнизе поверх верхнего края ткани
	for c in grid_cols:
		var top_p: Vector2 = PFGrid.snap_vec2(to_local(src_pts[c]))
		PFDrawUtil.draw_pixel_circle(self, top_p + Vector2(0.0, -1.0), 1, accent_color, outline_color)
