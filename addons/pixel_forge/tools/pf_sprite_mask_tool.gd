@tool
class_name PFSpriteMaskTool
extends Node
## Модуль Д12: Sprite Generator — Генератор вспомогательных текстур, масок и цветовых вариаций:
## - Генерация 1px маски контура (outline), маски hit-flash силуэта, emission/normal/depth карт;
## - Точная замена палитры (palette swap) и сохраняющие светотень цветовые вариации;
## - Генерация тайловых дизер-паттернов (Bayer 4x4, checkerboard, crosshatch);
## - Прямой экспорт сгенерированных PNG на диск из редактора или кода.

const _BAYER4: Array[int] = [
	0, 8, 2, 10,
	12, 4, 14, 6,
	3, 11, 1, 9,
	15, 7, 13, 5,
]

@export_enum("custom", "crimson_variant", "jade_spectral", "golden_relic", "corrupted_void") var preset_name: String = "jade_spectral":
	set(v):
		preset_name = v
		if v != "custom":
			PFSpriteGenPreset.builtin(v).apply_to(self)

@export var source_texture: Texture2D = null
@export_range(-0.5, 0.5, 0.02) var hue_shift: float = 0.12
@export_range(0.0, 2.0, 0.05) var sat_mult: float = 1.10
@export_range(0.4, 1.6, 0.05) var val_mult: float = 1.06
@export var tint_color: Color = Color("#6be8dc")
@export_range(0.0, 0.85, 0.05) var tint_mix: float = 0.48
@export var outline_color: Color = Color("#16121a")

@export_group("Generated Outputs (Inspector Preview)")
@export var preview_variant: Texture2D = null
@export var preview_outline_mask: Texture2D = null
@export var preview_flash_mask: Texture2D = null
@export var preview_emission_mask: Texture2D = null


func _validate_property(property: Dictionary) -> void:
	if property.name in ["preview_variant", "preview_outline_mask", "preview_flash_mask", "preview_emission_mask"]:
		property.usage &= ~PROPERTY_USAGE_STORAGE


func rebuild_all_masks() -> Dictionary:
	if source_texture == null:
		return {}
	var src: Image = source_texture.get_image()
	if src == null or src.is_empty():
		return {}
	var var_img: Image = generate_color_variation(src, hue_shift, sat_mult, val_mult, tint_color, tint_mix)
	var out_img: Image = generate_outline_mask(src, outline_color, false)
	var fl_img: Image = generate_flash_silhouette(src, Color.WHITE)
	var em_img: Image = PFTextureUtil.generate_emission_map(src, 0.72, 0.35)

	preview_variant = ImageTexture.create_from_image(var_img)
	preview_outline_mask = ImageTexture.create_from_image(out_img)
	preview_flash_mask = ImageTexture.create_from_image(fl_img)
	preview_emission_mask = ImageTexture.create_from_image(em_img) if em_img != null else null
	return {
		"variant": preview_variant,
		"outline": preview_outline_mask,
		"flash": preview_flash_mask,
		"emission": preview_emission_mask,
	}


## Генерирует чистую 1px маску контура вокруг (или внутри) непрозрачного силуэта.
static func generate_outline_mask(src: Image, col: Color = Color("#16121a"), inner_only: bool = false) -> Image:
	var w: int = src.get_width()
	var h: int = src.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.0, 0.0, 0.0, 0.0))
	for y in h:
		for x in w:
			var solid: bool = src.get_pixel(x, y).a >= 0.45
			var n_up: bool = (y > 0) and src.get_pixel(x, y - 1).a >= 0.45
			var n_dn: bool = (y < h - 1) and src.get_pixel(x, y + 1).a >= 0.45
			var n_lt: bool = (x > 0) and src.get_pixel(x - 1, y).a >= 0.45
			var n_rt: bool = (x < w - 1) and src.get_pixel(x + 1, y).a >= 0.45
			if inner_only:
				if solid and not (n_up and n_dn and n_lt and n_rt):
					out.set_pixel(x, y, col)
			else:
				if not solid and (n_up or n_dn or n_lt or n_rt):
					out.set_pixel(x, y, col)
	return out


## Генерирует однотонную маску силуэта (для hit-flash, теней или призраков).
static func generate_flash_silhouette(src: Image, fill_col: Color = Color.WHITE) -> Image:
	var w: int = src.get_width()
	var h: int = src.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var a: float = src.get_pixel(x, y).a
			if a >= 0.35:
				out.set_pixel(x, y, Color(fill_col.r, fill_col.g, fill_col.b, fill_col.a))
			else:
				out.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
	return out


## Точная замена палитры пиксель-в-пиксель (сохраняет альфу и резкость).
static func generate_palette_swap(
	src: Image,
	from_colors: PackedColorArray,
	to_colors: PackedColorArray,
	tolerance: float = 0.08
) -> Image:
	var w: int = src.get_width()
	var h: int = src.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var pairs: int = mini(from_colors.size(), to_colors.size())
	var tol2: float = tolerance * tolerance
	for y in h:
		for x in w:
			var c: Color = src.get_pixel(x, y)
			if c.a < 0.05:
				out.set_pixel(x, y, c)
				continue
			var mapped: Color = c
			for i in pairs:
				var fc: Color = from_colors[i]
				var dr: float = c.r - fc.r
				var dg: float = c.g - fc.g
				var db: float = c.b - fc.b
				if (dr * dr + dg * dg + db * db) <= tol2:
					var tc: Color = to_colors[i]
					mapped = Color(tc.r, tc.g, tc.b, c.a)
					break
			out.set_pixel(x, y, mapped)
	return out


## Генерирует стилизованную цветовую вариацию с сохранением светотеневого контраста.
static func generate_color_variation(
	src: Image,
	h_shift: float = 0.0,
	s_mult: float = 1.0,
	v_mult: float = 1.0,
	tint: Color = Color.WHITE,
	tint_weight: float = 0.0
) -> Image:
	var w: int = src.get_width()
	var h: int = src.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var c: Color = src.get_pixel(x, y)
			if c.a < 0.05:
				out.set_pixel(x, y, c)
				continue
			var luma: float = c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			var nh: float = fposmod(c.h + h_shift, 1.0)
			var ns: float = clampf(c.s * s_mult, 0.0, 1.0)
			var nv: float = clampf(c.v * v_mult, 0.0, 1.0)
			var shifted: Color = Color.from_hsv(nh, ns, nv, c.a)
			if tint_weight > 0.001:
				var tinted := Color(tint.r * (0.38 + 0.95 * luma), tint.g * (0.38 + 0.95 * luma), tint.b * (0.38 + 0.95 * luma), c.a)
				shifted = shifted.lerp(tinted, clampf(tint_weight, 0.0, 1.0))
			out.set_pixel(x, y, Color(clampf(shifted.r, 0.0, 1.0), clampf(shifted.g, 0.0, 1.0), clampf(shifted.b, 0.0, 1.0), c.a))
	return out


## Генерирует тайловую вспомогательную маску дизеринга ("bayer4", "checker", "scanline").
static func generate_dither_pattern(size_px: int = 16, pattern_style: String = "bayer4") -> Image:
	var sz: int = clampi(size_px, 4, 64)
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for y in sz:
		for x in sz:
			var v: float = 0.5
			match pattern_style:
				"checker":
					v = 1.0 if ((x + y) & 1) == 0 else 0.0
				"scanline":
					v = 1.0 if (y & 1) == 0 else 0.25
				_:
					v = (float(_BAYER4[(y & 3) * 4 + (x & 3)]) + 0.5) / 16.0
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	return img


func export_generated_pngs(output_dir: String, base_name: String = "sprite") -> Array[String]:
	var saved: Array[String] = []
	var res: Dictionary = rebuild_all_masks()
	if res.is_empty():
		return saved
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
	for k in res.keys():
		var tx: Texture2D = res[k] as Texture2D
		if tx == null:
			continue
		var im: Image = tx.get_image()
		if im == null or im.is_empty():
			continue
		var p: String = output_dir.path_join("%s_%s.png" % [base_name, String(k)])
		if im.save_png(ProjectSettings.globalize_path(p)) == OK:
			saved.append(p)
	return saved
