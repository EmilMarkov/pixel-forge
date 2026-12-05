@tool
class_name PFSpriteClip
extends Resource
## Покадровый спрайтовый клип Pixel Forge v2.0 (Side-View и Top-Down 4/8 направлений).
##
## Поддерживает:
## - покадровые текстуры (`frame_textures`) и опциональные карты нормалей (`frame_normal_textures`);
## - многонаправленные наборы кадров для Top-Down (`directional_textures`: down/up/left/right или s/se/e/ne/n/nw/w/sw)
##   с автоматическим горизонтальным зеркалированием (`auto_mirror_horizontal`);
## - индивидуальные длительности кадров (`frame_durations`, 1.0 = базовый шаг `1/fps`);
## - покадровые смещения, масштабы, повороты, события (`events`), сокеты (`sockets`) и хитбоксы (`hitboxes`);
## - прямую загрузку листов и метаданных, экспортированных Python-инструментарием `tools/pixel_kit/`.

@export var clip_name: String = "idle"
@export_range(1.0, 60.0, 1.0) var fps: float = 10.0
@export var loop: bool = true
@export var ease_curve: String = "stepped" # stepped | linear | ease_in | ease_out | ease_in_out | snappy_overshoot
@export var origin_px: Vector2 = Vector2.ZERO
@export var auto_mirror_horizontal: bool = true

@export var frames: PackedInt32Array = PackedInt32Array()
@export var frame_textures: Array[Texture2D] = []
@export var frame_normal_textures: Array[Texture2D] = []
@export var frame_durations: PackedFloat32Array = PackedFloat32Array()
@export var frame_offsets: Array[Vector2] = []
@export var frame_scales: Array[Vector2] = []
@export var frame_rotations_deg: PackedFloat32Array = PackedFloat32Array()

## Многонаправленные кадры для Top-Down: { String dir_key: Array[Texture2D] }
## Ключи 4-dir: "down", "up", "right", "left" (или 8-dir: "s", "se", "e", "ne", "n", "nw", "w", "sw")
@export var directional_textures: Dictionary = {}
## Опциональные карты нормалей по направлениям: { String dir_key: Array[Texture2D] }
@export var directional_normals: Dictionary = {}

## Словарь событий на кадрах: { int frame_idx: Array[String | Dictionary] }
@export var events: Dictionary = {}

## Словарь треков сокетов: { String socket_name: Array[Vector3(x, y, rot_deg)] }
@export var sockets: Dictionary = {}
## Опциональные направленные сокеты: { String dir_key: { String socket_name: Array[Vector3] } }
@export var directional_sockets: Dictionary = {}

## Словарь художественно размеченных хитбоксов: { int frame_idx: Array[Dictionary] }
@export var hitboxes: Dictionary = {}

const MIRROR_DIR_MAP := {
	"left": "right",
	"right": "left",
	"w": "e",
	"e": "w",
	"nw": "ne",
	"ne": "nw",
	"sw": "se",
	"se": "sw",
}


func get_frame_count(dir_key: String = "") -> int:
	if dir_key != "":
		var resolved: Dictionary = resolve_direction_textures(dir_key)
		var arr: Array = resolved.get("textures", []) as Array
		if not arr.is_empty():
			return arr.size()
	return maxi(1, maxi(frame_textures.size(), maxi(frames.size(), frame_offsets.size())))


func get_frame_duration_sec(idx: int) -> float:
	var base: float = 1.0 / maxf(1.0, fps)
	if idx >= 0 and idx < frame_durations.size() and frame_durations[idx] > 0.001:
		return base * frame_durations[idx]
	return base


func get_total_duration_sec(dir_key: String = "") -> float:
	var cnt: int = get_frame_count(dir_key)
	var total: float = 0.0
	for i in cnt:
		total += get_frame_duration_sec(i)
	return maxf(0.01, total)


func resolve_direction_textures(dir_key: String) -> Dictionary:
	if dir_key != "" and directional_textures.has(dir_key):
		return {
			"textures": directional_textures[dir_key] as Array,
			"normals": directional_normals.get(dir_key, []) as Array,
			"mirror_x": false,
			"resolved_dir": dir_key,
		}
	if auto_mirror_horizontal and MIRROR_DIR_MAP.has(dir_key):
		var opp: String = String(MIRROR_DIR_MAP[dir_key])
		if directional_textures.has(opp):
			return {
				"textures": directional_textures[opp] as Array,
				"normals": directional_normals.get(opp, []) as Array,
				"mirror_x": true,
				"resolved_dir": opp,
			}
	# Fallback на базовые frame_textures (например, side-view или первый доступный набор)
	if not frame_textures.is_empty():
		return {
			"textures": frame_textures,
			"normals": frame_normal_textures,
			"mirror_x": (dir_key == "left" or dir_key == "w" or dir_key == "nw" or dir_key == "sw"),
			"resolved_dir": dir_key,
		}
	if not directional_textures.is_empty():
		var first_k: String = String(directional_textures.keys()[0])
		return {
			"textures": directional_textures[first_k] as Array,
			"normals": directional_normals.get(first_k, []) as Array,
			"mirror_x": false,
			"resolved_dir": first_k,
		}
	return {"textures": [], "normals": [], "mirror_x": false, "resolved_dir": ""}


func get_frame_texture(idx: int, dir_key: String = "") -> Texture2D:
	if dir_key != "":
		var res: Dictionary = resolve_direction_textures(dir_key)
		var arr: Array = res.get("textures", []) as Array
		if not arr.is_empty():
			return arr[clampi(idx, 0, arr.size() - 1)] as Texture2D
	if frame_textures.is_empty():
		return null
	return frame_textures[clampi(idx, 0, frame_textures.size() - 1)]


func get_frame_normal_texture(idx: int, dir_key: String = "") -> Texture2D:
	if dir_key != "":
		var res: Dictionary = resolve_direction_textures(dir_key)
		var arr: Array = res.get("normals", []) as Array
		if not arr.is_empty():
			return arr[clampi(idx, 0, arr.size() - 1)] as Texture2D
	if frame_normal_textures.is_empty():
		return null
	return frame_normal_textures[clampi(idx, 0, frame_normal_textures.size() - 1)]


func get_frame_transform(idx: int) -> Dictionary:
	var off: Vector2 = frame_offsets[idx] if idx >= 0 and idx < frame_offsets.size() else Vector2.ZERO
	var sc: Vector2 = frame_scales[idx] if idx >= 0 and idx < frame_scales.size() else Vector2.ONE
	var rot: float = frame_rotations_deg[idx] if idx >= 0 and idx < frame_rotations_deg.size() else 0.0
	return {"offset": off, "scale": sc, "rotation_deg": rot}


func add_event(frame_idx: int, event_data: Variant) -> void:
	if event_data == null:
		return
	if event_data is String and String(event_data) == "":
		return
	var arr: Array = []
	if events.has(frame_idx):
		arr = events[frame_idx] as Array
	if not arr.has(event_data):
		arr.append(event_data)
	events[frame_idx] = arr


func get_events_at(frame_idx: int) -> Array:
	if events.has(frame_idx):
		return events[frame_idx] as Array
	var skey: String = str(frame_idx)
	if events.has(skey):
		return events[skey] as Array
	return []


func set_socket_track(socket_name: String, track: Array[Vector3], dir_key: String = "") -> void:
	if dir_key != "":
		if not directional_sockets.has(dir_key):
			directional_sockets[dir_key] = {}
		(directional_sockets[dir_key] as Dictionary)[socket_name] = track
	else:
		sockets[socket_name] = track


func get_socket_pose(socket_name: String, frame_idx: int, dir_key: String = "") -> Vector3:
	var mirror_x: bool = false
	var raw_track: Variant = null
	if dir_key != "" and directional_sockets.has(dir_key):
		var dm: Dictionary = directional_sockets[dir_key] as Dictionary
		if dm.has(socket_name):
			raw_track = dm[socket_name]
	if raw_track == null and dir_key != "" and auto_mirror_horizontal and MIRROR_DIR_MAP.has(dir_key):
		var opp: String = String(MIRROR_DIR_MAP[dir_key])
		if directional_sockets.has(opp):
			var dm2: Dictionary = directional_sockets[opp] as Dictionary
			if dm2.has(socket_name):
				raw_track = dm2[socket_name]
				mirror_x = true
	if raw_track == null and sockets.has(socket_name):
		raw_track = sockets[socket_name]
	if raw_track == null:
		return Vector3.ZERO
	var v: Variant = null
	if raw_track is Array:
		var arr: Array = raw_track as Array
		if arr.is_empty():
			return Vector3.ZERO
		v = arr[clampi(frame_idx, 0, arr.size() - 1)]
	elif raw_track is Dictionary:
		var d: Dictionary = raw_track as Dictionary
		if d.has(frame_idx):
			v = d[frame_idx]
		elif d.has(str(frame_idx)):
			v = d[str(frame_idx)]
	if v is Vector3:
		var p: Vector3 = v as Vector3
		return Vector3(-p.x, p.y, -p.z) if mirror_x else p
	return Vector3.ZERO


func get_hitboxes_at(frame_idx: int) -> Array:
	if hitboxes.has(frame_idx):
		return hitboxes[frame_idx] as Array
	var skey: String = str(frame_idx)
	if hitboxes.has(skey):
		return hitboxes[skey] as Array
	return []


static func eval_curve(t: float, curve_name: String) -> float:
	var u: float = clampf(t, 0.0, 1.0)
	match curve_name:
		"stepped":
			return 1.0 if u >= 1.0 else 0.0
		"ease_in":
			return u * u
		"ease_out":
			return 1.0 - (1.0 - u) * (1.0 - u)
		"ease_in_out":
			return u * u * (3.0 - 2.0 * u)
		"snappy_overshoot":
			var s: float = 1.70158
			var m: float = u - 1.0
			return 1.0 + (s + 1.0) * (m * m * m) + s * (m * m)
		_:
			return u


## Загружает универсальный JSON-манифест покадровых спрайтов из `tools/pixel_kit/`
## и возвращает `{ "clips": Dictionary[String, PFSpriteClip], "sprite_frames": SpriteFrames, "meta": Dictionary }`.
static func load_sheet_json(json_path: String) -> Dictionary:
	var result := {"clips": {}, "sprite_frames": SpriteFrames.new(), "meta": {}}
	var abs_path: String = ProjectSettings.globalize_path(json_path) if json_path.begins_with("res://") else json_path
	if not FileAccess.file_exists(abs_path) and not FileAccess.file_exists(json_path):
		return result
	var txt: String = FileAccess.get_file_as_string(json_path if FileAccess.file_exists(json_path) else abs_path)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return result
	var data: Dictionary = parsed as Dictionary
	result["meta"] = data

	var base_dir: String = json_path.get_base_dir()
	var frame_w: int = int(data.get("frame_size", [32, 32])[0])
	var frame_h: int = int(data.get("frame_size", [32, 32])[1])
	var orig_arr: Array = data.get("origin", [frame_w * 0.5, frame_h - 1]) as Array
	var default_orig := Vector2(float(orig_arr[0]), float(orig_arr[1]))
	var sf: SpriteFrames = result["sprite_frames"] as SpriteFrames
	if sf.has_animation("default"):
		sf.remove_animation("default")

	var sheet_cache: Dictionary = {}
	var clips_dict: Dictionary = data.get("clips", {}) as Dictionary
	for cname_v in clips_dict.keys():
		var cname: String = String(cname_v)
		var cdef: Dictionary = clips_dict[cname] as Dictionary
		var clip := PFSpriteClip.new()
		clip.clip_name = cname
		clip.fps = float(cdef.get("fps", data.get("fps", 10.0)))
		clip.loop = bool(cdef.get("loop", true))
		clip.origin_px = default_orig
		clip.auto_mirror_horizontal = bool(cdef.get("auto_mirror_horizontal", true))

		# Длительности кадров
		if cdef.has("durations") and cdef["durations"] is Array:
			var durs := PackedFloat32Array()
			for dv in (cdef["durations"] as Array):
				durs.append(float(dv))
			clip.frame_durations = durs

		# События
		if cdef.has("events") and cdef["events"] is Dictionary:
			var evd: Dictionary = cdef["events"] as Dictionary
			for ek in evd.keys():
				var fi: int = int(ek)
				var ev_val: Variant = evd[ek]
				if ev_val is Array:
					for item in (ev_val as Array):
						clip.add_event(fi, item)
				else:
					clip.add_event(fi, ev_val)

		# Сокеты
		if cdef.has("sockets") and cdef["sockets"] is Dictionary:
			var sd: Dictionary = cdef["sockets"] as Dictionary
			for sk in sd.keys():
				var tr: Array[Vector3] = []
				for pt in (sd[sk] as Array):
					if pt is Array and (pt as Array).size() >= 2:
						var pa: Array = pt as Array
						tr.append(Vector3(float(pa[0]), float(pa[1]), float(pa[2]) if pa.size() >= 3 else 0.0))
				clip.set_socket_track(String(sk), tr)

		# Хитбоксы
		if cdef.has("hitboxes") and cdef["hitboxes"] is Dictionary:
			var hbd: Dictionary = cdef["hitboxes"] as Dictionary
			for hk in hbd.keys():
				clip.hitboxes[int(hk)] = hbd[hk]

		# Загрузка текстур (обычный лист или направленные листы для Top-Down!)
		if cdef.has("directions") and cdef["directions"] is Dictionary:
			var dirs_d: Dictionary = cdef["directions"] as Dictionary
			for dkey_v in dirs_d.keys():
				var dkey: String = String(dkey_v)
				var dinfo: Dictionary = dirs_d[dkey] as Dictionary
				var ftexs: Array[Texture2D] = _slice_strip_entry(base_dir, dinfo, frame_w, frame_h, sheet_cache)
				clip.directional_textures[dkey] = ftexs
				if dinfo.has("normal_sheet"):
					var ninfo := {"sheet": dinfo["normal_sheet"], "frames": dinfo.get("frames", ftexs.size()), "row": dinfo.get("row", 0), "start_col": dinfo.get("start_col", 0)}
					clip.directional_normals[dkey] = _slice_strip_entry(base_dir, ninfo, frame_w, frame_h, sheet_cache)
				var anim_id: String = "%s_%s" % [cname, dkey]
				_add_to_sprite_frames(sf, anim_id, ftexs, clip)
			# Первый доступный набор делаем fallback frame_textures
			if clip.directional_textures.has("down"):
				clip.frame_textures.assign(clip.directional_textures["down"] as Array)
			elif clip.directional_textures.has("right"):
				clip.frame_textures.assign(clip.directional_textures["right"] as Array)
			elif not clip.directional_textures.is_empty():
				var fk: String = String(clip.directional_textures.keys()[0])
				clip.frame_textures.assign(clip.directional_textures[fk] as Array)
		else:
			var ftexs2: Array[Texture2D] = _slice_strip_entry(base_dir, cdef, frame_w, frame_h, sheet_cache)
			clip.frame_textures = ftexs2
			if cdef.has("normal_sheet"):
				var ninfo2 := {"sheet": cdef["normal_sheet"], "frames": cdef.get("frames", ftexs2.size()), "row": cdef.get("row", 0), "start_col": cdef.get("start_col", 0)}
				clip.frame_normal_textures = _slice_strip_entry(base_dir, ninfo2, frame_w, frame_h, sheet_cache)
			_add_to_sprite_frames(sf, cname, ftexs2, clip)

		(result["clips"] as Dictionary)[cname] = clip
	return result


static func _slice_strip_entry(base_dir: String, info: Dictionary, fw: int, fh: int, cache: Dictionary) -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	var rel_sheet: String = String(info.get("sheet", ""))
	if rel_sheet == "":
		return out
	var sheet_path: String = rel_sheet if rel_sheet.begins_with("res://") else base_dir.path_join(rel_sheet)
	var base_tex: Texture2D = null
	if cache.has(sheet_path):
		base_tex = cache[sheet_path] as Texture2D
	else:
		var abs_p: String = ProjectSettings.globalize_path(sheet_path) if sheet_path.begins_with("res://") else sheet_path
		var img := Image.new()
		if img.load(abs_p) == OK:
			base_tex = ImageTexture.create_from_image(img)
			cache[sheet_path] = base_tex
	if base_tex == null:
		return out
	var row: int = int(info.get("row", 0))
	var start_col: int = int(info.get("start_col", 0))
	var count: int = int(info.get("frames", maxi(1, int(base_tex.get_width()) / maxi(1, fw))))
	for i in count:
		var at := AtlasTexture.new()
		at.atlas = base_tex
		at.region = Rect2(float((start_col + i) * fw), float(row * fh), float(fw), float(fh))
		out.append(at)
	return out


static func _add_to_sprite_frames(sf: SpriteFrames, anim_name: String, ftexs: Array[Texture2D], clip: PFSpriteClip) -> void:
	if ftexs.is_empty():
		return
	if sf.has_animation(anim_name):
		sf.remove_animation(anim_name)
	sf.add_animation(anim_name)
	sf.set_animation_speed(anim_name, clip.fps)
	sf.set_animation_loop(anim_name, clip.loop)
	for i in ftexs.size():
		var dur_mult: float = clip.frame_durations[i] if i < clip.frame_durations.size() and clip.frame_durations[i] > 0.001 else 1.0
		sf.add_frame(anim_name, ftexs[i], dur_mult)
