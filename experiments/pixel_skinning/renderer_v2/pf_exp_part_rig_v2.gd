@tool
class_name PFExpPartRigV2
extends RefCounted
## Загрузчик и Scale3x-препроцессор для Experimental Pixel Skinning v2.
##
## Ключевое свойство честности эксперимента (§33):
## Поддерживает загрузку КАК исходного набора v1 (`assets/mira_c_parts/` — для Renderer-only сравнения),
## ТАК и улучшенного набора v2 (`assets/mira_c_parts_v2/` — с промежуточными ракурсами torso_front_mid/back_mid
## и семантическими масками тонких деталей `*_mask.png`)!

const V1_PARTS_DIR := "res://experiments/pixel_skinning/assets/mira_c_parts"
const V2_PARTS_DIR := "res://experiments/pixel_skinning/assets/mira_c_parts_v2"

static var _cache: Dictionary = {}

var parts_dir: String = V2_PARTS_DIR
var meta: Dictionary = {}
var palette_lut: ImageTexture = null
var tex_3x: Dictionary = {}       # part_name -> ImageTexture (Scale3x)
var mask_3x: Dictionary = {}      # part_name -> ImageTexture (Scale3x semantic feature mask, optional)
var src_size_1x: Dictionary = {}  # part_name -> Vector2
var has_mid_torso_views: bool = false
var load_time_ms: float = 0.0


static func get_or_load(dir_path: String = V2_PARTS_DIR) -> PFExpPartRigV2:
	if _cache.has(dir_path):
		return _cache[dir_path] as PFExpPartRigV2
	var rig := PFExpPartRigV2.new()
	rig.load_from_dir(dir_path)
	_cache[dir_path] = rig
	return rig


func load_from_dir(dir_path: String) -> void:
	var t0: int = Time.get_ticks_usec()
	parts_dir = dir_path
	tex_3x.clear()
	mask_3x.clear()
	src_size_1x.clear()
	has_mid_torso_views = false

	var meta_path: String = dir_path.path_join("parts_meta.json")
	if FileAccess.file_exists(meta_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
		if parsed is Dictionary:
			meta = parsed as Dictionary

	var lut_img: Image = PFExpPartRig._load_image(dir_path.path_join("mira_palette_lut.png"))
	if lut_img != null:
		palette_lut = ImageTexture.create_from_image(lut_img)

	var part_names: Array[String] = [
		"arm_near", "arm_far",
		"leg_near", "leg_far",
		"torso_side", "torso_front_mid", "torso_front34", "torso_back_mid", "torso_back34",
		"capelet", "coat_tail",
		"head_fwd", "head_up", "head_down", "head_front34", "head_back34",
		"hair_bun",
		"boot_near", "boot_far",
		"hand_near", "hand_far",
		"tool_bag",
		"tuning_fork",
	]
	for pn in part_names:
		var part_p: String = dir_path.path_join(pn + ".png")
		if not FileAccess.file_exists(part_p):
			continue
		var img1: Image = PFExpPartRig._load_image(part_p)
		if img1 == null:
			continue
		src_size_1x[pn] = Vector2(float(img1.get_width()), float(img1.get_height()))
		var img3: Image = PFExpPartRig.scale3x_epx(img1)
		tex_3x[pn] = ImageTexture.create_from_image(img3)

		var mask_p: String = dir_path.path_join(pn + "_mask.png")
		if FileAccess.file_exists(mask_p):
			var m_img1: Image = PFExpPartRig._load_image(mask_p)
			if m_img1 != null:
				var m_img3: Image = PFExpPartRig.scale3x_epx(m_img1)
				mask_3x[pn] = ImageTexture.create_from_image(m_img3)

	has_mid_torso_views = tex_3x.has("torso_front_mid") and tex_3x.has("torso_back_mid")
	load_time_ms = float(Time.get_ticks_usec() - t0) / 1000.0


func has_part(part_name: String) -> bool:
	return tex_3x.has(part_name)


func get_tex(part_name: String) -> ImageTexture:
	return tex_3x.get(part_name, null) as ImageTexture


func get_mask_tex(part_name: String) -> ImageTexture:
	return mask_3x.get(part_name, null) as ImageTexture


func get_size_1x(part_name: String) -> Vector2:
	return src_size_1x.get(part_name, Vector2(12.0, 12.0)) as Vector2
