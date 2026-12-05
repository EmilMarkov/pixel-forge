@tool
class_name PFExpMultiViewRigV3
extends RefCounted
## Загрузчик и Scale3x-препроцессор для Multi-View Skin Atlas v3 (`assets/mira_multiview_v3/`).
##
## Переиспользует проверенный алгоритм Scale3x EPX из `PFExpPartRig` (без дублирования кода, §3),
## загружает все 109 переиспользуемых ракурсов частей тела, 75 семантических масок и контрольные точки
## `metadata/multiview_meta.json`, а также фиксирует точный объём загруженных текстур и VRAM (§76).

const MV_DIR := "res://experiments/pixel_skinning/assets/mira_multiview_v3"

static var _cache: Dictionary = {}

var base_dir: String = MV_DIR
var meta: Dictionary = {}
var palette_lut: ImageTexture = null
var tex_3x: Dictionary = {}       # part_name -> ImageTexture (Scale3x)
var mask_3x: Dictionary = {}      # part_name -> ImageTexture (Scale3x)
var src_size_1x: Dictionary = {}  # part_name -> Vector2

var load_time_ms: float = 0.0
var texture_count: int = 0
var mask_count: int = 0
var estimated_vram_kb: float = 0.0


static func get_or_load(dir_path: String = MV_DIR) -> PFExpMultiViewRigV3:
	if _cache.has(dir_path):
		return _cache[dir_path] as PFExpMultiViewRigV3
	var rig := PFExpMultiViewRigV3.new()
	rig.load_from_dir(dir_path)
	_cache[dir_path] = rig
	return rig


func load_from_dir(dir_path: String) -> void:
	var t0: int = Time.get_ticks_usec()
	base_dir = dir_path
	tex_3x.clear()
	mask_3x.clear()
	src_size_1x.clear()
	texture_count = 0
	mask_count = 0
	var total_bytes: int = 0

	var meta_path: String = dir_path.path_join("metadata/multiview_meta.json")
	if FileAccess.file_exists(meta_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
		if parsed is Dictionary:
			meta = parsed as Dictionary

	var lut_img: Image = PFExpPartRig._load_image(dir_path.path_join("mira_palette_lut.png"))
	if lut_img != null:
		palette_lut = ImageTexture.create_from_image(lut_img)
		total_bytes += lut_img.get_width() * lut_img.get_height() * 4

	var parts_dict: Dictionary = meta.get("parts", {}) as Dictionary
	for pname_v in parts_dict.keys():
		var pname: String = String(pname_v)
		var entry: Dictionary = parts_dict[pname] as Dictionary
		var rel_f: String = String(entry.get("file", ""))
		if rel_f == "":
			continue
		var full_p: String = dir_path.path_join(rel_f)
		if not FileAccess.file_exists(full_p):
			continue
		var img1: Image = PFExpPartRig._load_image(full_p)
		if img1 == null:
			continue
		src_size_1x[pname] = Vector2(float(img1.get_width()), float(img1.get_height()))
		var img3: Image = PFExpPartRig.scale3x_epx(img1)
		tex_3x[pname] = ImageTexture.create_from_image(img3)
		texture_count += 1
		total_bytes += img3.get_width() * img3.get_height() * 4

		var rel_m: Variant = entry.get("mask", null)
		if rel_m is String and String(rel_m) != "":
			var full_m: String = dir_path.path_join(String(rel_m))
			if FileAccess.file_exists(full_m):
				var m1: Image = PFExpPartRig._load_image(full_m)
				if m1 != null:
					var m3: Image = PFExpPartRig.scale3x_epx(m1)
					mask_3x[pname] = ImageTexture.create_from_image(m3)
					mask_count += 1
					total_bytes += m3.get_width() * m3.get_height() * 4

	estimated_vram_kb = float(total_bytes) / 1024.0
	load_time_ms = float(Time.get_ticks_usec() - t0) / 1000.0


func has_part(part_name: String) -> bool:
	return tex_3x.has(part_name)


func get_tex(part_name: String) -> ImageTexture:
	return tex_3x.get(part_name, null) as ImageTexture


func get_mask_tex(part_name: String) -> ImageTexture:
	return mask_3x.get(part_name, null) as ImageTexture


func get_size_1x(part_name: String) -> Vector2:
	return src_size_1x.get(part_name, Vector2(14.0, 14.0)) as Vector2


func get_anchor(group_name: String) -> Dictionary:
	var anchors: Dictionary = meta.get("anchors", {}) as Dictionary
	return anchors.get(group_name, {}) as Dictionary


func get_landmarks(group_name: String, view_key: String) -> Dictionary:
	var lms: Dictionary = meta.get("landmarks", {}) as Dictionary
	var grp: Dictionary = lms.get(group_name, {}) as Dictionary
	return grp.get(view_key, {}) as Dictionary
