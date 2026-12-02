@tool
class_name PFTextureUtil
extends RefCounted
## Кеширующий генератор пиксельных текстур Pixel Forge:
## - Квантованные радиальные карты света без размытой «грязи»;
## - Приближённые карты нормалей (alpha-bevel + Sobel градиент яркости);
## - Карты глубины для 2D-спрайтов;
## - Прямая загрузка PNG с диска.

static var _radial_cache: Dictionary = {}
static var _normal_cache: Dictionary = {}
static var _depth_cache: Dictionary = {}
static var _emission_cache: Dictionary = {}
static var _png_cache: Dictionary = {}


const _BAYER4: Array[int] = [
	0, 8, 2, 10,
	12, 4, 14, 6,
	3, 11, 1, 9,
	15, 7, 13, 5,
]


static func make_quantized_radial_light(
	radius_px: int,
	steps: int = 6,
	softness: float = 0.0,
	bounce_bias: float = 0.0,
	dither_falloff: bool = true
) -> ImageTexture:
	var rad: int = clampi(radius_px, 12, 256)
	var st: int = clampi(steps, 2, 16)
	var key := "%d|%d|%.2f|%.2f|%d" % [rad, st, softness, bounce_bias, 1 if dither_falloff else 0]
	if _radial_cache.has(key):
		var cached: ImageTexture = _radial_cache[key] as ImageTexture
		if is_instance_valid(cached):
			return cached

	var sz: int = rad * 2
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := float(rad) - 0.5
	var inv_r := 1.0 / maxf(1.0, float(rad))
	for y in sz:
		for x in sz:
			var dx: float = (float(x) - c) * inv_r
			var dy: float = (float(y) - c) * inv_r
			if bounce_bias > 0.001 and dy > 0.0:
				dy /= (1.0 + bounce_bias)
			var dist2: float = dx * dx + dy * dy
			if dist2 >= 1.0:
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, 0.0))
				continue
			# Плавное квадратичное затухание (1 - r^2)^2 без жёсткого «прожекторного» обреза на границе!
			var t: float = 1.0 - dist2
			var raw: float = t * t
			var q: float = raw
			if dither_falloff:
				var b_idx: int = (y & 3) * 4 + (x & 3)
				var b_off: float = (float(_BAYER4[b_idx]) + 0.5) / 16.0 - 0.5
				var scaled: float = clampf(raw * float(st) + b_off * 0.85, 0.0, float(st))
				q = floorf(scaled) / float(st)
			else:
				q = PFGrid.quantize_scalar(raw, st)
			if softness > 0.001:
				q = lerpf(q, raw, clampf(softness, 0.0, 1.0))
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, q))
	var tex := ImageTexture.create_from_image(img)
	_radial_cache[key] = tex
	return tex


static func generate_pixel_normal_map(
	albedo: Image,
	strength: float = 2.4,
	bevel_px: int = 2
) -> Image:
	if albedo == null or albedo.is_empty():
		return null
	var w: int = albedo.get_width()
	var h: int = albedo.get_height()
	var key := "%d|%dx%d|%.2f|%d" % [albedo.get_rid().get_id(), w, h, strength, bevel_px]
	if _normal_cache.has(key):
		var cached: Image = _normal_cache[key] as Image
		if cached != null and not cached.is_empty():
			return cached

	var heights := PackedFloat32Array()
	heights.resize(w * h)

	# 1. Вычисляем карту высот: яркость материала + скруглённый скос от прозрачного края (bevel)
	var edge_dist := PackedFloat32Array()
	edge_dist.resize(w * h)
	var bev: int = maxi(1, bevel_px)
	for y in h:
		for x in w:
			var idx: int = y * w + x
			var c: Color = albedo.get_pixel(x, y)
			if c.a < 0.15:
				edge_dist[idx] = 0.0
				heights[idx] = 0.0
				continue
			var min_d: float = float(bev + 1)
			for oy in range(-bev, bev + 1):
				for ox in range(-bev, bev + 1):
					var sx: int = x + ox
					var sy: int = y + oy
					var solid: bool = false
					if sx >= 0 and sx < w and sy >= 0 and sy < h:
						solid = albedo.get_pixel(sx, sy).a >= 0.15
					if not solid:
						var d: float = sqrt(float(ox * ox + oy * oy))
						if d < min_d:
							min_d = d
			var bevel_h: float = clampf(min_d / float(bev + 1), 0.0, 1.0)
			var luma: float = c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			edge_dist[idx] = bevel_h
			heights[idx] = bevel_h * 0.65 + luma * 0.35

	# 2. Преобразуем высоту в tangent-space нормаль через градиент Sobel
	var norm_img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var c: Color = albedo.get_pixel(x, y)
			if c.a < 0.15:
				norm_img.set_pixel(x, y, Color(0.5, 0.5, 1.0, 0.0))
				continue
			var xl: int = maxi(0, x - 1)
			var xr: int = mini(w - 1, x + 1)
			var yu: int = maxi(0, y - 1)
			var yd: int = mini(h - 1, y + 1)
			var tl: float = heights[yu * w + xl]
			var tc: float = heights[yu * w + x]
			var tr: float = heights[yu * w + xr]
			var ml: float = heights[y * w + xl]
			var mr: float = heights[y * w + xr]
			var bl: float = heights[yd * w + xl]
			var bc: float = heights[yd * w + x]
			var br: float = heights[yd * w + xr]

			var gx: float = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl)
			var gy: float = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr)
			# В 2D Godot Y направлен вниз, а +Y нормали (зелёный канал) — вверх по экрану
			var n := Vector3(-gx * strength, gy * strength, 1.0).normalized()
			norm_img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5, c.a))

	_normal_cache[key] = norm_img
	return norm_img


static func generate_depth_map(albedo: Image, bevel_px: int = 3) -> Image:
	if albedo == null or albedo.is_empty():
		return null
	var w: int = albedo.get_width()
	var h: int = albedo.get_height()
	var key := "%d|%dx%d|%d" % [albedo.get_rid().get_id(), w, h, bevel_px]
	if _depth_cache.has(key):
		var cached: Image = _depth_cache[key] as Image
		if cached != null and not cached.is_empty():
			return cached

	var depth_img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var bev: int = maxi(1, bevel_px)
	for y in h:
		for x in w:
			var c: Color = albedo.get_pixel(x, y)
			if c.a < 0.15:
				depth_img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var min_d: float = float(bev + 1)
			for oy in range(-bev, bev + 1):
				for ox in range(-bev, bev + 1):
					var sx: int = x + ox
					var sy: int = y + oy
					var solid: bool = false
					if sx >= 0 and sx < w and sy >= 0 and sy < h:
						solid = albedo.get_pixel(sx, sy).a >= 0.15
					if not solid:
						var d: float = sqrt(float(ox * ox + oy * oy))
						if d < min_d:
							min_d = d
			var edge_h: float = clampf(min_d / float(bev + 1), 0.0, 1.0)
			var luma: float = c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			var val: float = clampf(edge_h * 0.58 + luma * 0.27 + (float(y) / maxf(1.0, float(h))) * 0.15, 0.0, 1.0)
			var q: float = PFGrid.quantize_scalar(val, 8)
			depth_img.set_pixel(x, y, Color(q * 0.85, q * 0.95, minf(1.0, q * 1.1), c.a))

	_depth_cache[key] = depth_img
	return depth_img


static func generate_emission_map(
	albedo: Image,
	luma_threshold: float = 0.72,
	sat_threshold: float = 0.35
) -> Image:
	if albedo == null or albedo.is_empty():
		return null
	var w: int = albedo.get_width()
	var h: int = albedo.get_height()
	var key := "%d|%dx%d|%.2f|%.2f" % [albedo.get_rid().get_id(), w, h, luma_threshold, sat_threshold]
	if _emission_cache.has(key):
		var cached: Image = _emission_cache[key] as Image
		if cached != null and not cached.is_empty():
			return cached

	var em_img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var c: Color = albedo.get_pixel(x, y)
			if c.a < 0.15:
				em_img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var luma: float = c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			var cmax: float = maxf(c.r, maxf(c.g, c.b))
			var cmin: float = minf(c.r, minf(c.g, c.b))
			var sat: float = (cmax - cmin) / cmax if cmax > 0.001 else 0.0
			if luma >= luma_threshold or (sat >= sat_threshold and luma >= luma_threshold * 0.62):
				em_img.set_pixel(x, y, c)
			else:
				em_img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))

	_emission_cache[key] = em_img
	return em_img


static func make_palette_texture(colors: PackedColorArray) -> ImageTexture:
	var count: int = maxi(1, colors.size())
	var img := Image.create(count, 1, false, Image.FORMAT_RGBA8)
	if colors.is_empty():
		img.set_pixel(0, 0, Color.WHITE)
	else:
		for i in count:
			img.set_pixel(i, 0, colors[i])
	return ImageTexture.create_from_image(img)


static func load_png_direct(res_path: String) -> ImageTexture:
	if _png_cache.has(res_path):
		var cached: ImageTexture = _png_cache[res_path] as ImageTexture
		if is_instance_valid(cached):
			return cached
	if not FileAccess.file_exists(res_path):
		return null
	var img := Image.load_from_file(ProjectSettings.globalize_path(res_path))
	if img == null or img.is_empty():
		return null
	var tex := ImageTexture.create_from_image(img)
	_png_cache[res_path] = tex
	return tex
