@tool
class_name PFExpDirectRigV5
extends RefCounted
## Загрузчик алгоритмического Direct Artwork Atlas v5 (`assets/mira_direct_v5/res_*`).
##
## Для каждого из 102 реальных художественных ракурсов загружает пару текстур:
##   1) `tex_1x[part]` — оригинальный спрайт Master Artwork со снятой внешней 1px чёрной
##      обводкой + color bleed (100% внутренних деталей и лица сохранены).
##   2) `aux_1x[part]` — упакованная вспомогательная карта:
##      - R: 2.5D EDT цилиндрическая/купольная карта высоты (0..1)
##      - G: семантическая маска защиты критичных 1px деталей (глаза, шпилька, нефрит, пряжка, зубцы)
##      - A: альфа силуэта

const DEFAULT_DIR := "res://experiments/pixel_skinning/assets/mira_direct_v5/res_112"

static var _cache: Dictionary = {}

var base_dir: String = DEFAULT_DIR
var meta: Dictionary = {}
var tex_1x: Dictionary = {}    # part_name -> ImageTexture (outline-stripped RGBA)
var aux_1x: Dictionary = {}    # part_name -> ImageTexture (R=Height2.5D, G=FeatureProtect, A=Alpha)
var src_size: Dictionary = {}  # part_name -> Vector2

var target_height_px: int = 112
var art_scale_vs_logic: float = 112.0 / 49.0
var scale_vs_native: float = 1.0
var load_time_ms: float = 0.0
var texture_count: int = 0
var estimated_vram_kb: float = 0.0
var disk_bytes_total: int = 0


static func get_or_load(dir_path: String = DEFAULT_DIR) -> PFExpDirectRigV5:
	if _cache.has(dir_path):
		return _cache[dir_path] as PFExpDirectRigV5
	var rig := PFExpDirectRigV5.new()
	rig.load_from_dir(dir_path)
	_cache[dir_path] = rig
	return rig


func load_from_dir(dir_path: String) -> void:
	var t0: int = Time.get_ticks_usec()
	base_dir = dir_path
	tex_1x.clear()
	aux_1x.clear()
	src_size.clear()
	texture_count = 0
	disk_bytes_total = 0
	var total_bytes: int = 0

	var meta_path: String = dir_path.path_join("metadata/multiview_meta.json")
	if FileAccess.file_exists(meta_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
		if parsed is Dictionary:
			meta = parsed as Dictionary

	target_height_px = int(meta.get("target_height_px", 112))
	art_scale_vs_logic = float(meta.get("art_scale_vs_logic", float(target_height_px) / 49.0))
	scale_vs_native = float(meta.get("scale_vs_native", float(target_height_px) / 112.0))

	var parts_dict: Dictionary = meta.get("parts", {}) as Dictionary
	for pname_v in parts_dict.keys():
		var pname: String = String(pname_v)
		var entry: Dictionary = parts_dict[pname] as Dictionary
		var rel_f: String = String(entry.get("file", ""))
		var rel_aux: String = String(entry.get("aux_file", ""))
		if rel_f == "":
			continue
		var abs_p: String = ProjectSettings.globalize_path(dir_path.path_join(rel_f))
		var img := Image.new()
		if img.load(abs_p) != OK:
			continue
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		src_size[pname] = Vector2(float(img.get_width()), float(img.get_height()))
		tex_1x[pname] = ImageTexture.create_from_image(img)
		texture_count += 1
		total_bytes += img.get_width() * img.get_height() * 4
		var fa := FileAccess.open(abs_p, FileAccess.READ)
		if fa != null:
			disk_bytes_total += fa.get_length()
			fa.close()

		if rel_aux != "":
			var abs_aux: String = ProjectSettings.globalize_path(dir_path.path_join(rel_aux))
			var aux_img := Image.new()
			if aux_img.load(abs_aux) == OK:
				if aux_img.get_format() != Image.FORMAT_RGBA8:
					aux_img.convert(Image.FORMAT_RGBA8)
				aux_1x[pname] = ImageTexture.create_from_image(aux_img)
				texture_count += 1
				total_bytes += aux_img.get_width() * aux_img.get_height() * 4
				var fb := FileAccess.open(abs_aux, FileAccess.READ)
				if fb != null:
					disk_bytes_total += fb.get_length()
					fb.close()

	estimated_vram_kb = float(total_bytes) / 1024.0
	load_time_ms = float(Time.get_ticks_usec() - t0) / 1000.0


func has_part(part_name: String) -> bool:
	return tex_1x.has(part_name)


func get_tex(part_name: String) -> ImageTexture:
	return tex_1x.get(part_name, null) as ImageTexture


func get_aux(part_name: String) -> ImageTexture:
	return aux_1x.get(part_name, null) as ImageTexture


func get_size(part_name: String) -> Vector2:
	return src_size.get(part_name, Vector2(24.0, 24.0)) as Vector2


func get_anchor(group_name: String) -> Dictionary:
	var anchors: Dictionary = meta.get("anchors", {}) as Dictionary
	return anchors.get(group_name, {}) as Dictionary


func get_landmarks(group_name: String, view_key: String) -> Dictionary:
	var lms: Dictionary = meta.get("landmarks", {}) as Dictionary
	var grp: Dictionary = lms.get(group_name, {}) as Dictionary
	return grp.get(view_key, {}) as Dictionary
