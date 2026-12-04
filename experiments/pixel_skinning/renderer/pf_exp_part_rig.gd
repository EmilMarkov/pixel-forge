@tool
class_name PFExpPartRig
extends RefCounted
## Загрузчик и Scale3x (AdvMAME3x) препроцессор переиспользуемых частей Миры для Experimental Pixel Skinning.
##
## Ключевое свойство RotSprite:
## Каждая 1x пиксельная текстура части тела один раз при загрузке масштабируется в 3x
## с помощью Edge-Aware Scale3x — сглаживая диагональные ступеньки БЕЗ создания единого нового цвета
## (100% сохранение авторской палитры Миры!).

const PARTS_DIR := "res://experiments/pixel_forge_parts" # fallback unused
const DEFAULT_PARTS_DIR := "res://experiments/pixel_skinning/assets/mira_c_parts"

static var _cache: Dictionary = {} # dir_path -> PFExpPartRig


var parts_dir: String = DEFAULT_PARTS_DIR
var meta: Dictionary = {}
var palette_lut: ImageTexture = null
var tex_3x: Dictionary = {}      # part_name -> ImageTexture (Scale3x)
var src_size_1x: Dictionary = {} # part_name -> Vector2
var load_time_ms: float = 0.0


static func get_or_load(dir_path: String = DEFAULT_PARTS_DIR) -> PFExpPartRig:
	if _cache.has(dir_path):
		return _cache[dir_path] as PFExpPartRig
	var rig := PFExpPartRig.new()
	rig.load_from_dir(dir_path)
	_cache[dir_path] = rig
	return rig


func load_from_dir(dir_path: String) -> void:
	var t0: int = Time.get_ticks_usec()
	parts_dir = dir_path
	tex_3x.clear()
	src_size_1x.clear()

	var meta_path: String = dir_path.path_join("parts_meta.json")
	if FileAccess.file_exists(meta_path):
		var txt: String = FileAccess.get_file_as_string(meta_path)
		var parsed: Variant = JSON.parse_string(txt)
		if parsed is Dictionary:
			meta = parsed as Dictionary

	var lut_img: Image = _load_image(dir_path.path_join("mira_palette_lut.png"))
	if lut_img != null:
		palette_lut = ImageTexture.create_from_image(lut_img)

	var part_names: Array[String] = [
		"arm_near", "arm_far",
		"leg_near", "leg_far",
		"torso_side", "torso_front34", "torso_back34",
		"capelet", "coat_tail",
		"head_fwd", "head_up", "head_down", "head_front34", "head_back34",
		"hair_bun",
		"boot_near", "boot_far",
		"hand_near", "hand_far",
		"tool_bag",
		"tuning_fork",
	]
	for pn in part_names:
		var img1: Image = _load_image(dir_path.path_join(pn + ".png"))
		if img1 == null:
			continue
		src_size_1x[pn] = Vector2(float(img1.get_width()), float(img1.get_height()))
		var img3: Image = scale3x_epx(img1)
		tex_3x[pn] = ImageTexture.create_from_image(img3)

	load_time_ms = float(Time.get_ticks_usec() - t0) / 1000.0


static func _load_image(res_path: String) -> Image:
	var abs_p: String = ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_p):
		var im := Image.new()
		if im.load(abs_p) == OK:
			if im.get_format() != Image.FORMAT_RGBA8:
				im.convert(Image.FORMAT_RGBA8)
			return im
	var t: Texture2D = ResourceLoader.load(res_path) as Texture2D
	if t != null:
		var im2: Image = t.get_image()
		if im2 != null:
			if im2.get_format() != Image.FORMAT_RGBA8:
				im2.convert(Image.FORMAT_RGBA8)
			return im2
	return null


static func _col_eq(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.002 and absf(a.g - b.g) < 0.002 and absf(a.b - b.b) < 0.002 and absf(a.a - b.a) < 0.05


## Точный алгоритм AdvMAME3x / Scale3x (ядро RotSprite):
## Увеличивает пиксель-арт в 3x по 8-связной окрестности БЕЗ размытия и БЕЗ новых оттенков!
static func scale3x_epx(src: Image) -> Image:
	var w: int = src.get_width()
	var h: int = src.get_height()
	var dst := Image.create(w * 3, h * 3, false, Image.FORMAT_RGBA8)
	var empty := Color(0.0, 0.0, 0.0, 0.0)

	for y in h:
		for x in w:
			var E: Color = src.get_pixel(x, y)
			var A: Color = src.get_pixel(x - 1, y - 1) if (x > 0 and y > 0) else empty
			var B: Color = src.get_pixel(x, y - 1) if y > 0 else empty
			var C: Color = src.get_pixel(x + 1, y - 1) if (x + 1 < w and y > 0) else empty
			var D: Color = src.get_pixel(x - 1, y) if x > 0 else empty
			var F: Color = src.get_pixel(x + 1, y) if x + 1 < w else empty
			var G: Color = src.get_pixel(x - 1, y + 1) if (x > 0 and y + 1 < h) else empty
			var H: Color = src.get_pixel(x, y + 1) if y + 1 < h else empty
			var I: Color = src.get_pixel(x + 1, y + 1) if (x + 1 < w and y + 1 < h) else empty

			var B_ne_H: bool = not _col_eq(B, H)
			var D_ne_F: bool = not _col_eq(D, F)
			var D_eq_B: bool = _col_eq(D, B)
			var B_eq_F: bool = _col_eq(B, F)
			var D_eq_H: bool = _col_eq(D, H)
			var H_eq_F: bool = _col_eq(H, F)

			var E0: Color = D if (B_ne_H and D_ne_F and D_eq_B) else E
			var E1: Color = B if (B_ne_H and D_ne_F and ((D_eq_B and not _col_eq(E, C)) or (B_eq_F and not _col_eq(E, A)))) else E
			var E2: Color = F if (B_ne_H and D_ne_F and B_eq_F) else E
			var E3: Color = D if (B_ne_H and D_ne_F and ((D_eq_B and not _col_eq(E, G)) or (D_eq_H and not _col_eq(E, A)))) else E
			var E4: Color = E
			var E5: Color = F if (B_ne_H and D_ne_F and ((B_eq_F and not _col_eq(E, I)) or (H_eq_F and not _col_eq(E, C)))) else E
			var E6: Color = D if (B_ne_H and D_ne_F and D_eq_H) else E
			var E7: Color = H if (B_ne_H and D_ne_F and ((D_eq_H and not _col_eq(E, I)) or (H_eq_F and not _col_eq(E, G)))) else E
			var E8: Color = F if (B_ne_H and D_ne_F and H_eq_F) else E

			var ox: int = x * 3
			var oy: int = y * 3
			dst.set_pixel(ox, oy, E0)
			dst.set_pixel(ox + 1, oy, E1)
			dst.set_pixel(ox + 2, oy, E2)
			dst.set_pixel(ox, oy + 1, E3)
			dst.set_pixel(ox + 1, oy + 1, E4)
			dst.set_pixel(ox + 2, oy + 1, E5)
			dst.set_pixel(ox, oy + 2, E6)
			dst.set_pixel(ox + 1, oy + 2, E7)
			dst.set_pixel(ox + 2, oy + 2, E8)
	return dst


func get_tex(part_name: String) -> ImageTexture:
	return tex_3x.get(part_name, null) as ImageTexture


func get_size_1x(part_name: String) -> Vector2:
	return src_size_1x.get(part_name, Vector2(12.0, 12.0)) as Vector2
