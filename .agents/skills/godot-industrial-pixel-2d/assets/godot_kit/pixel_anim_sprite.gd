class_name PixelAnimSprite
extends AnimatedSprite2D
## Автономный AnimatedSprite2D для манифестов JSON + PNG-лент (без внешних зависимостей).
## Сохраняет точку опоры (origin) при смене клипа и при flip_h. Читает свежие PNG напрямую с диска.

signal frame_event(event_name: StringName)

var manifest: Dictionary = {}
var _flip := false
var _last_ev_frame := -1
var _last_ev_anim := &""


func load_manifest(json_path: String) -> bool:
	centered = false
	if not FileAccess.file_exists(json_path):
		push_warning("PixelAnimSprite: manifest not found: %s" % json_path)
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	if not (parsed is Dictionary):
		push_warning("PixelAnimSprite: invalid JSON: %s" % json_path)
		return false
	var base_dir := json_path.get_base_dir()
	var base_fs := _v2i(parsed.get("frame_size", [32, 32]), Vector2i(32, 32))
	var base_ori := _v2(parsed.get("origin", [base_fs.x / 2.0, base_fs.y]), Vector2(base_fs.x / 2.0, base_fs.y))

	var sf := SpriteFrames.new()
	if sf.has_animation(&"default"):
		sf.remove_animation(&"default")

	var anims_out := {}
	var raw_anims: Dictionary = parsed.get("animations", {})
	for aname in raw_anims:
		var a: Dictionary = raw_anims[aname]
		var fpath := String(a.get("file", ""))
		if fpath == "":
			continue
		if not fpath.begins_with("res://"):
			fpath = base_dir.path_join(fpath)
		var tex := _load_png(fpath)
		if tex == null:
			continue
		var fs := _v2i(a.get("frame_size", null), base_fs)
		var ori := _v2(a.get("origin", null), base_ori if fs == base_fs else Vector2(fs.x / 2.0, fs.y))
		var count := maxi(1, int(a.get("frames", 1)))
		var fps := float(a.get("fps", 8.0))
		var loop := bool(a.get("loop", true))
		sf.add_animation(aname)
		sf.set_animation_speed(aname, fps)
		sf.set_animation_loop(aname, loop)
		for i in count:
			var at := AtlasTexture.new()
			at.atlas = tex
			at.region = Rect2(i * fs.x, 0, fs.x, mini(fs.y, tex.get_height()))
			at.filter_clip = true
			sf.add_frame(aname, at)
		var evs := {}
		if a.get("events") is Dictionary:
			for k in a["events"]:
				evs[int(String(k))] = StringName(String(a["events"][k]))
		anims_out[String(aname)] = {"frame_size": fs, "origin": ori, "events": evs}

	manifest = {"frame_size": base_fs, "origin": base_ori, "animations": anims_out}
	sprite_frames = sf
	if not animation_changed.is_connected(_sync_offset):
		animation_changed.connect(_sync_offset)
	if not frame_changed.is_connected(_on_frame_changed):
		frame_changed.connect(_on_frame_changed)
	var names := sf.get_animation_names()
	if names.size() > 0:
		animation = &"idle" if sf.has_animation(&"idle") else StringName(names[0])
	_sync_offset()
	return names.size() > 0


func play_clip(clip_name: StringName, restart: bool = false) -> void:
	if sprite_frames == null or not sprite_frames.has_animation(clip_name):
		return
	if animation == clip_name and is_playing() and not restart:
		return
	animation = clip_name
	frame = 0
	_last_ev_frame = -1
	_last_ev_anim = clip_name
	play(clip_name)
	_on_frame_changed()


func set_facing_left(is_left: bool) -> void:
	if _flip == is_left and flip_h == is_left:
		return
	_flip = is_left
	flip_h = is_left
	_sync_offset()


func _sync_offset() -> void:
	if manifest.is_empty():
		return
	var a: Dictionary = (manifest["animations"] as Dictionary).get(String(animation), {})
	var ori: Vector2 = a.get("origin", manifest["origin"])
	var fs: Vector2i = a.get("frame_size", manifest["frame_size"])
	offset = Vector2(-(fs.x - ori.x), -ori.y) if flip_h else Vector2(-ori.x, -ori.y)


func _on_frame_changed() -> void:
	if manifest.is_empty():
		return
	if animation == _last_ev_anim and frame == _last_ev_frame:
		return
	_last_ev_anim = animation
	_last_ev_frame = frame
	var a: Dictionary = (manifest["animations"] as Dictionary).get(String(animation), {})
	var evs: Dictionary = a.get("events", {})
	if evs.has(frame):
		frame_event.emit(evs[frame])


static func _load_png(res_path: String) -> Texture2D:
	if not FileAccess.file_exists(res_path):
		return null
	var img := Image.load_from_file(ProjectSettings.globalize_path(res_path))
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


static func _v2i(v: Variant, def: Vector2i) -> Vector2i:
	if v is Array and (v as Array).size() >= 2:
		return Vector2i(int(v[0]), int(v[1]))
	return def


static func _v2(v: Variant, def: Vector2) -> Vector2:
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	return def
