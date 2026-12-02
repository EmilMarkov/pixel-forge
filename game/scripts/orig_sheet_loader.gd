class_name OrigSheetLoader
extends RefCounted
## Загрузчик оригинальных спрайт-листов и текстур «Ниже звона» (JSON-манифесты + PNG-ленты).
## Поддерживает создание AnimatedSprite2D с точным origin и извлечение отдельных кадров
## для передачи в PFPixelSkin2D (FULL_FRAME_OVERRIDE) без потери динамического освещения и эффектов.

const ORIG_ROOT := "res://game/assets/orig"

static var _sheet_cache: Dictionary = {}  # json_path -> {"frames": SpriteFrames, "meta": Dictionary}
static var _tex_cache: Dictionary = {}    # resolved_path -> Texture2D


static func remap_path(orig_path: String) -> String:
	if orig_path.begins_with("res://game/assets/orig/"):
		return orig_path
	if orig_path.begins_with("res://assets/"):
		return ORIG_ROOT + "/" + orig_path.substr("res://assets/".length())
	if orig_path.begins_with("res://rooms/"):
		return ORIG_ROOT + "/rooms/" + orig_path.substr("res://rooms/".length())
	return orig_path


static func load_tex(path: String) -> Texture2D:
	var rp: String = remap_path(path)
	if _tex_cache.has(rp):
		return _tex_cache[rp] as Texture2D
	var tex: Texture2D = null
	if ResourceLoader.exists(rp):
		tex = load(rp) as Texture2D
	if tex == null and FileAccess.file_exists(rp):
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(rp)
		var img := Image.new()
		if img.load_png_from_buffer(bytes) == OK:
			tex = ImageTexture.create_from_image(img)
	if tex != null:
		_tex_cache[rp] = tex
	return tex


static func resolve_anim_manifest(set_name: String) -> String:
	var candidates: Array[String] = [
		"%s/anim/props/%s.json" % [ORIG_ROOT, set_name],
		"%s/anim/npcs/%s.json" % [ORIG_ROOT, set_name],
		"%s/anim/enemies/%s.json" % [ORIG_ROOT, set_name],
		"%s/anim/mira/%s.json" % [ORIG_ROOT, set_name],
	]
	for p in candidates:
		if FileAccess.file_exists(p):
			return p
	return ""


static func load_sheet(json_path: String) -> Dictionary:
	var rp: String = remap_path(json_path)
	if _sheet_cache.has(rp):
		return _sheet_cache[rp] as Dictionary
	if not FileAccess.file_exists(rp):
		return {}
	var text: String = FileAccess.get_file_as_string(rp)
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {}
	var raw: Dictionary = json.data as Dictionary
	var base_dir: String = rp.get_base_dir()
	var fs: Vector2i = _vec2i(raw.get("frame_size", [16, 16]), Vector2i(16, 16))
	var origin: Vector2 = _vec2(raw.get("origin", [fs.x * 0.5, fs.y]), Vector2(fs.x * 0.5, fs.y))

	var frames := SpriteFrames.new()
	if frames.has_animation(&"default"):
		frames.remove_animation(&"default")

	var anims_meta: Dictionary = {}
	var anims_raw: Variant = raw.get("animations", {})
	if anims_raw is Dictionary:
		for anim_name_v in (anims_raw as Dictionary).keys():
			var anim_name: String = String(anim_name_v)
			var a_raw: Variant = (anims_raw as Dictionary)[anim_name_v]
			if not (a_raw is Dictionary):
				continue
			var a: Dictionary = a_raw as Dictionary
			var rel_file: String = String(a.get("file", ""))
			if rel_file == "":
				continue
			var img_path: String = remap_path(rel_file) if rel_file.begins_with("res://") else base_dir.path_join(rel_file)
			var tex: Texture2D = load_tex(img_path)
			if tex == null:
				continue
			var afs: Vector2i = _vec2i(a.get("frame_size", null), fs)
			var a_orig: Vector2 = _vec2(a.get("origin", null), origin if afs == fs else Vector2(afs.x * 0.5, afs.y))
			var count: int = maxi(1, int(a.get("frames", 1)))
			var max_fit: int = maxi(1, int(tex.get_width() / maxi(1, afs.x)))
			count = mini(count, max_fit)
			var fps: float = float(a.get("fps", 8.0))
			var loop_b: bool = bool(a.get("loop", true))
			frames.add_animation(StringName(anim_name))
			frames.set_animation_speed(StringName(anim_name), fps)
			frames.set_animation_loop(StringName(anim_name), loop_b)
			var fh: int = mini(afs.y, tex.get_height())
			for i in count:
				var at := AtlasTexture.new()
				at.atlas = tex
				at.region = Rect2(float(i * afs.x), 0.0, float(afs.x), float(fh))
				at.filter_clip = true
				frames.add_frame(StringName(anim_name), at)
			anims_meta[anim_name] = {
				"frames": count,
				"fps": fps,
				"loop": loop_b,
				"frame_size": afs,
				"origin": a_orig,
			}

	var meta := {
		"name": String(raw.get("name", rp.get_file().get_basename())),
		"frame_size": fs,
		"origin": origin,
		"animations": anims_meta,
	}
	var entry := {"frames": frames, "meta": meta}
	_sheet_cache[rp] = entry
	return entry


static func anim_offset(meta: Dictionary, anim_name: String, flip_h: bool = false) -> Vector2:
	var anims: Dictionary = meta.get("animations", {}) as Dictionary
	var a: Dictionary = anims.get(anim_name, {}) as Dictionary
	var o: Vector2 = a.get("origin", meta.get("origin", Vector2.ZERO)) as Vector2
	var fs: Vector2i = a.get("frame_size", meta.get("frame_size", Vector2i(16, 16))) as Vector2i
	if flip_h:
		return Vector2(-(float(fs.x) - o.x), -o.y)
	return Vector2(-o.x, -o.y)


static func make_anim_sprite(json_path: String, anim_name: StringName = &"idle", flip_h: bool = false) -> AnimatedSprite2D:
	var sheet: Dictionary = load_sheet(json_path)
	if sheet.is_empty():
		return null
	var sf: SpriteFrames = sheet["frames"] as SpriteFrames
	var meta: Dictionary = sheet["meta"] as Dictionary
	var sp := AnimatedSprite2D.new()
	sp.centered = false
	sp.sprite_frames = sf
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var resolved: StringName = anim_name
	if not sf.has_animation(resolved):
		if sf.has_animation(&"idle"):
			resolved = &"idle"
		elif sf.get_animation_names().size() > 0:
			resolved = sf.get_animation_names()[0]
	sp.animation = resolved
	sp.flip_h = flip_h
	sp.offset = anim_offset(meta, String(resolved), flip_h)
	sp.set_meta(&"sheet_meta", meta)
	sp.play(resolved)
	return sp


static func get_frame_tex_and_origin(sheet: Dictionary, anim_name: StringName, frame_idx: int) -> Dictionary:
	if sheet.is_empty():
		return {}
	var sf: SpriteFrames = sheet["frames"] as SpriteFrames
	var meta: Dictionary = sheet["meta"] as Dictionary
	var resolved: StringName = anim_name
	if not sf.has_animation(resolved):
		if sf.has_animation(&"idle"):
			resolved = &"idle"
		elif sf.get_animation_names().size() > 0:
			resolved = sf.get_animation_names()[0]
		else:
			return {}
	var cnt: int = sf.get_frame_count(resolved)
	if cnt <= 0:
		return {}
	var fi: int = clampi(frame_idx, 0, cnt - 1)
	var anims: Dictionary = meta.get("animations", {}) as Dictionary
	var a: Dictionary = anims.get(String(resolved), {}) as Dictionary
	var orig: Vector2 = a.get("origin", meta.get("origin", Vector2.ZERO)) as Vector2
	return {
		"texture": sf.get_frame_texture(resolved, fi),
		"origin": orig,
		"fps": float(a.get("fps", 8.0)),
		"loop": bool(a.get("loop", true)),
		"count": cnt,
	}


static func _vec2i(v: Variant, def: Vector2i) -> Vector2i:
	if v is Array and (v as Array).size() >= 2:
		return Vector2i(int((v as Array)[0]), int((v as Array)[1]))
	return def


static func _vec2(v: Variant, def: Vector2) -> Vector2:
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float((v as Array)[0]), float((v as Array)[1]))
	return def
