@tool
class_name PFDrawUtil
extends RefCounted
## Целочисленный пиксельный растеризатор для Pixel Forge:
## Рисует кости IK, цепи, шарфы и ленты строго по пиксельной сетке (без антиалиасинга),
## с чёткой 1px тёмной обводкой, основным телом и контурным бликом.


static func draw_pixel_line(
	ci: CanvasItem,
	a: Vector2,
	b: Vector2,
	col: Color,
	thickness: int = 1
) -> void:
	if ci == null:
		return
	var t: int = maxi(1, thickness)
	var x0: int = int(roundf(a.x))
	var y0: int = int(roundf(a.y))
	var x1: int = int(roundf(b.x))
	var y1: int = int(roundf(b.y))

	var dx: int = absi(x1 - x0)
	var sx: int = 1 if x0 < x1 else -1
	var dy: int = -absi(y1 - y0)
	var sy: int = 1 if y0 < y1 else -1
	var err: int = dx + dy
	var half: int = t / 2
	var sz := Vector2(float(t), float(t))

	var guard: int = 0
	while guard < 1024:
		guard += 1
		ci.draw_rect(Rect2(Vector2(float(x0 - half), float(y0 - half)), sz), col)
		if x0 == x1 and y0 == y1:
			break
		var e2: int = 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy


static func draw_pixel_circle(
	ci: CanvasItem,
	center: Vector2,
	radius_px: int,
	fill_col: Color,
	outline_col: Color = Color(0.0, 0.0, 0.0, 0.0)
) -> void:
	if ci == null:
		return
	var cx: float = roundf(center.x)
	var cy: float = roundf(center.y)
	var r: int = maxi(0, radius_px)
	if r == 0:
		if outline_col.a > 0.01:
			ci.draw_rect(Rect2(Vector2(cx - 1.0, cy - 1.0), Vector2(3.0, 3.0)), outline_col)
		ci.draw_rect(Rect2(Vector2(cx, cy), Vector2(1.0, 1.0)), fill_col)
		return

	if outline_col.a > 0.01:
		var ro: int = r + 1
		for dy in range(-ro, ro + 1):
			var span_o: int = int(floor(sqrt(maxf(0.0, float(ro * ro - dy * dy))) + 0.35))
			if span_o <= 0:
				continue
			ci.draw_rect(
				Rect2(Vector2(cx - float(span_o), cy + float(dy)), Vector2(float(span_o * 2 + 1), 1.0)),
				outline_col
			)

	for dy in range(-r, r + 1):
		var span: int = int(floor(sqrt(maxf(0.0, float(r * r - dy * dy))) + 0.35))
		ci.draw_rect(
			Rect2(Vector2(cx - float(span), cy + float(dy)), Vector2(float(span * 2 + 1), 1.0)),
			fill_col
		)


static func draw_pixel_outlined_limb(
	ci: CanvasItem,
	a: Vector2,
	b: Vector2,
	fill_col: Color,
	outline_col: Color,
	thickness: int = 3,
	highlight_col: Color = Color(0.0, 0.0, 0.0, 0.0)
) -> void:
	if ci == null:
		return
	var th: int = maxi(1, thickness)
	if outline_col.a > 0.01:
		draw_pixel_line(ci, a, b, outline_col, th + 2)
	draw_pixel_line(ci, a, b, fill_col, th)
	if highlight_col.a > 0.01:
		var dir: Vector2 = b - a
		if dir.length_squared() > 1.0:
			var n: Vector2 = dir.normalized()
			var perp: Vector2 = PFGrid.snap_vec2(Vector2(-n.y, n.x))
			var inset_a: Vector2 = a.lerp(b, 0.12)
			var inset_b: Vector2 = a.lerp(b, 0.86)
			draw_pixel_line(ci, inset_a + perp, inset_b + perp, highlight_col, 1)


static func draw_pixel_ribbon(
	ci: CanvasItem,
	points: PackedVector2Array,
	widths: PackedFloat32Array,
	fill_col: Color,
	outline_col: Color,
	shade_col: Color = Color(0.0, 0.0, 0.0, 0.0)
) -> void:
	if ci == null or points.size() < 2:
		return
	var n_pts: int = points.size()

	# Проход 1: тёмная 1px внешняя обводка
	if outline_col.a > 0.01:
		for i in range(n_pts - 1):
			var w_i: int = maxi(1, int(roundf(widths[i] if i < widths.size() else 2.0)))
			draw_pixel_line(ci, points[i], points[i + 1], outline_col, w_i + 2)
		for i in n_pts:
			var rad: int = maxi(0, int(floor((widths[i] if i < widths.size() else 2.0) * 0.5)))
			draw_pixel_circle(ci, points[i], rad + 1, outline_col)

	# Проход 2: теневой нижний/задний край
	if shade_col.a > 0.01:
		for i in range(n_pts - 1):
			var w_s: int = maxi(1, int(roundf(widths[i] if i < widths.size() else 2.0)))
			draw_pixel_line(ci, points[i] + Vector2(0.0, 1.0), points[i + 1] + Vector2(0.0, 1.0), shade_col, w_s)

	# Проход 3: основная заливка в пиксельной сетке
	for i in range(n_pts - 1):
		var w_f: int = maxi(1, int(roundf(widths[i] if i < widths.size() else 2.0)))
		draw_pixel_line(ci, points[i], points[i + 1], fill_col, w_f)
	for i in n_pts:
		var rad2: int = maxi(0, int(floor((widths[i] if i < widths.size() else 2.0) * 0.5)))
		draw_pixel_circle(ci, points[i], rad2, fill_col)
