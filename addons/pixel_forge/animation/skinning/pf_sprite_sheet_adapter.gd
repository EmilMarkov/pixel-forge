@tool
class_name PFSpriteSheetAdapter
extends RefCounted
## Универсальный адаптер спрайт-листов (JSON-манифест + PNG-ленты) в единые клипы PFPixelPoseClip!
## Устраняет параллельные анимационные движки: привязывает художественные кадры, точный origin,
## размеченные сокеты (item_root/item_tip/heel/sole/toe), события и опциональный sidecar-файл `.pfmeta.json`
## прямо внутрь PFPixelPoseClip, управляемого PFLayeredAnimator2D и PFAnimationController2D.

static var _tex_cache: Dictionary = {}


static func load_texture_safe(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	if tex == null and FileAccess.file_exists(path):
		var img := Image.new()
		if img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) == OK:
			tex = ImageTexture.create_from_image(img)
	if tex != null:
		_tex_cache[path] = tex
	return tex


## Прикрепляет художественные спрайтовые кадры из JSON-манифеста к клипам микшера PFLayeredAnimator2D!
## `clip_mapping`: { pose_clip_name -> sheet_anim_name } (например, {"strike": "attack", "stop": "run_stop"}).
## `skeleton_hint`: опциональный PFPixelSkeleton2D для начальной привязки суставов + авто-извлечение пиксельной геометрии.
static func attach_manifest_to_animator(
	animator: PFLayeredAnimator2D,
	manifest_json_path: String,
	clip_mapping: Dictionary,
	profile: PFRigProfile = null,
	event_remap: Dictionary = {}
) -> int:
	if animator == null or not FileAccess.file_exists(manifest_json_path):
		return 0
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_json_path))
	if not (parsed is Dictionary):
		return 0
	var raw: Dictionary = parsed as Dictionary
	var base_dir: String = manifest_json_path.get_base_dir()
	var def_fs: Vector2i = _vec2i(raw.get("frame_size", [64, 64]), Vector2i(64, 64))
	var def_orig: Vector2 = _vec2(raw.get("origin", [def_fs.x * 0.5, def_fs.y]), Vector2(def_fs.x * 0.5, def_fs.y))
	var anims: Dictionary = raw.get("animations", {}) as Dictionary
	var anchors: Dictionary = raw.get("anchors", {}) as Dictionary

	# Проверяем необязательный sidecar-файл ручной разметки (.pfmeta.json)
	var sidecar_path: String = manifest_json_path.get_basename() + ".pfmeta.json"
	var sidecar: Dictionary = {}
	if FileAccess.file_exists(sidecar_path):
		var sc_v: Variant = JSON.parse_string(FileAccess.get_file_as_string(sidecar_path))
		if sc_v is Dictionary:
			sidecar = sc_v as Dictionary

	var attached_count: int = 0
	for pose_clip_name_v in clip_mapping.keys():
		var pose_clip_name: String = String(pose_clip_name_v)
		var spec_raw: String = String(clip_mapping[pose_clip_name_v])
		var sheet_anim_name: String = spec_raw
		var slice_start: int = 0
		var slice_end: int = -1
		if spec_raw.contains(":"):
			var parts: PackedStringArray = spec_raw.split(":", false, 1)
			sheet_anim_name = parts[0]
			var rng_str: String = parts[1]
			if rng_str.contains(".."):
				var bounds: PackedStringArray = rng_str.split("..", false, 1)
				slice_start = maxi(0, int(bounds[0]))
				slice_end = maxi(slice_start, int(bounds[1]))
			else:
				slice_start = maxi(0, int(rng_str))
				slice_end = slice_start

		if not anims.has(sheet_anim_name):
			continue
		var clip: PFPixelPoseClip = animator.get_pose_clip(pose_clip_name)
		if clip == null:
			# Если специального pose-клипа ещё нет (например, strike_air) — наследуем базовый strike/idle
			var base_fallback: PFPixelPoseClip = animator.get_pose_clip("strike" if pose_clip_name.begins_with("strike") else "idle")
			if base_fallback == null:
				continue
			clip = base_fallback.duplicate(true) as PFPixelPoseClip
			clip.clip_name = pose_clip_name
		# Создаём независимую копию клипа, чтобы не мутировать глобальный кеш PFPoseLibrary для других персонажей!
		var own_clip: PFPixelPoseClip = clip.duplicate(true) as PFPixelPoseClip
		var a_dict: Dictionary = anims[sheet_anim_name] as Dictionary
		var rel_file: String = String(a_dict.get("file", ""))
		if rel_file == "":
			continue
		var img_path: String = rel_file if rel_file.begins_with("res://") else base_dir.path_join(rel_file)
		var sheet_tex: Texture2D = load_texture_safe(img_path)
		if sheet_tex == null:
			continue

		var afs: Vector2i = _vec2i(a_dict.get("frame_size", null), def_fs)
		var a_orig: Vector2 = _vec2(a_dict.get("origin", null), def_orig if afs == def_fs else Vector2(afs.x * 0.5, afs.y))
		var total_frames: int = clampi(int(a_dict.get("frames", 1)), 1, maxi(1, int(sheet_tex.get_width() / maxi(1, afs.x))))
		var f_from: int = clampi(slice_start, 0, total_frames - 1)
		var f_to: int = clampi(slice_end, f_from, total_frames - 1) if slice_end >= 0 else (total_frames - 1)
		var n_frames: int = maxi(1, f_to - f_from + 1)
		var a_fps: float = maxf(1.0, float(a_dict.get("fps", 10.0)))
		var a_events: Dictionary = a_dict.get("events", {}) as Dictionary
		var sheet_img: Image = sheet_tex.get_image()

		var meta_frames: Array[PFSpriteFrameMeta] = []
		var sidecar_anim: Array = (sidecar.get(sheet_anim_name, []) as Array) if sidecar.has(sheet_anim_name) else []
		var any_mapped_event: bool = false

		for local_i in n_frames:
			var fi: int = f_from + local_i
			var at := AtlasTexture.new()
			at.atlas = sheet_tex
			at.region = Rect2(float(fi * afs.x), 0.0, float(afs.x), float(mini(afs.y, sheet_tex.get_height())))
			at.filter_clip = true

			var fm := PFSpriteFrameMeta.new()
			fm.frame_index = local_i
			fm.texture = at
			fm.origin_px = a_orig
			fm.pivot_px = a_orig
			fm.duration_weight = 1.0

			# Извлекаем реальные пиксельные точки опоры (heel/sole/toe), высоту силуэта и сокет латунного оружия
			var u_frame: float = float(local_i) / float(maxi(1, n_frames))
			_populate_frame_geometry_from_image(fm, sheet_img, fi * afs.x, afs, a_orig, own_clip, u_frame, profile, anchors, sheet_anim_name, fi)

			# События из манифеста (привязанные строго к кадру!)
			var f_key: String = str(fi)
			if a_events.has(f_key):
				var ev_raw: String = String(a_events[f_key])
				var clip_ev_key: String = "%s:%s" % [pose_clip_name, ev_raw]
				var ev_mapped: String = String(event_remap.get(clip_ev_key, event_remap.get(ev_raw, ev_raw)))
				if ev_mapped != "":
					fm.events = PackedStringArray([ev_mapped])
					any_mapped_event = true

			# Поверх авто-анализа накладываем ручную разметку художника из .pfmeta.json (если сохранена!)
			if fi < sidecar_anim.size() and sidecar_anim[fi] is Dictionary:
				fm.apply_dict(sidecar_anim[fi] as Dictionary)

			meta_frames.append(fm)

		own_clip.sprite_frames = meta_frames
		own_clip.sprite_fps = a_fps
		own_clip.sprite_anim_name = sheet_anim_name
		# Согласуем длительность с художественной лентой (для нециклических действий и idle/fall/recover)
		if n_frames >= 2 and (not own_clip.loop or pose_clip_name in ["idle", "fall", "attack_recovery"]):
			own_clip.duration = float(n_frames) / a_fps
		if any_mapped_event:
			own_clip.sprite_events_authoritative = true
		animator.register_pose_clip(own_clip)
		attached_count += 1

	return attached_count


## Сохраняет ручную разметку кадров клипа в sidecar-файл `.pfmeta.json` рядом с манифестом!
static func save_sidecar_annotations(manifest_json_path: String, clip: PFPixelPoseClip) -> Error:
	if clip == null or clip.sprite_frames.is_empty():
		return ERR_INVALID_PARAMETER
	var sidecar_path: String = manifest_json_path.get_basename() + ".pfmeta.json"
	var root: Dictionary = {}
	if FileAccess.file_exists(sidecar_path):
		var old_v: Variant = JSON.parse_string(FileAccess.get_file_as_string(sidecar_path))
		if old_v is Dictionary:
			root = old_v as Dictionary
	var key: String = clip.sprite_anim_name if clip.sprite_anim_name != "" else clip.clip_name
	var arr: Array = []
	for fm in clip.sprite_frames:
		arr.append(fm.to_dict() if fm != null else {})
	root[key] = arr
	var fa: FileAccess = FileAccess.open(sidecar_path, FileAccess.WRITE)
	if fa == null:
		return FileAccess.get_open_error()
	fa.store_string(JSON.stringify(root, "  "))
	fa.close()
	return OK


static func _populate_frame_geometry_from_image(
	fm: PFSpriteFrameMeta,
	img: Image,
	x0: int,
	fs: Vector2i,
	orig: Vector2,
	clip: PFPixelPoseClip,
	u_frame: float,
	profile: PFRigProfile,
	anchors: Dictionary,
	anim_name: String,
	src_frame_idx: int = 0
) -> void:
	# 1. Контакты стоп из контактных окон/позы клипа
	fm.contact_near = clip.sample_contact(u_frame, true)
	fm.contact_far = clip.sample_contact(u_frame, false)
	var sample_p: PFPixelPose = clip.sample(u_frame, false)
	fm.foot_pivot_near = sample_p.foot_pivot_near
	fm.foot_pivot_far = sample_p.foot_pivot_far

	var pel_h: float = profile.pelvis_height if profile != null else 21.5
	var foot_min_x: float = -4.0
	var foot_max_x: float = 4.0
	var top_y: float = -44.0
	var best_tip: Vector2 = Vector2(18.0, -24.0)
	var has_brass: bool = false
	var brass_score: float = -1.0

	if img != null and not img.is_empty():
		var ih: int = mini(fs.y, img.get_height())
		var iw: int = img.get_width()
		var f_xs: Array[float] = []
		var found_top: bool = false
		for y in ih:
			for lx in fs.x:
				var gx: int = x0 + lx
				if gx < 0 or gx >= iw:
					continue
				var c: Color = img.get_pixel(gx, y)
				if c.a < 0.5:
					continue
				var rx: float = float(lx) - orig.x
				var ry: float = float(y) - orig.y
				if not found_top:
					top_y = ry
					found_top = true
				if ry >= -4.0 and ry <= 1.5:
					f_xs.append(rx)
				# Ищем латунный камертон / булаву по характерной тёплой золотой хроматичности (без кожи!)
				if c.r > 0.68 and c.g > 0.52 and c.b < 0.46 and (c.r - c.b) > 0.22:
					var dist2: float = rx * rx + (ry + 22.0) * (ry + 22.0)
					if dist2 > brass_score:
						brass_score = dist2
						best_tip = Vector2(rx, ry)
						has_brass = true
		if not f_xs.is_empty():
			f_xs.sort()
			foot_min_x = f_xs[0]
			foot_max_x = f_xs[f_xs.size() - 1]

	# Заполняем анатомически согласованные точки кадра (относительно origin)
	var mid_x: float = (foot_min_x + foot_max_x) * 0.5
	var sole_n_x: float = clampf(foot_max_x - 2.0, -14.0, 14.0) if fm.contact_near >= fm.contact_far else clampf(foot_min_x + 2.0, -14.0, 14.0)
	var sole_f_x: float = clampf(foot_min_x + 2.0, -14.0, 14.0) if fm.contact_near >= fm.contact_far else clampf(foot_max_x - 2.0, -14.0, 14.0)
	var sole_n_y: float = 0.0 if fm.contact_near >= 0.45 else -4.0
	var sole_f_y: float = 0.0 if fm.contact_far >= 0.45 else -4.0

	fm.joints["pelvis"] = Vector2(mid_x * 0.25, -pel_h + sample_p.crouch)
	fm.joints["neck"] = Vector2(mid_x * 0.25 + sin(deg_to_rad(sample_p.lean_deg)) * 13.0, top_y + 11.0)
	fm.joints["head"] = Vector2(mid_x * 0.25 + sin(deg_to_rad(sample_p.lean_deg)) * 15.0, top_y + 5.0)
	fm.joints["sole_n"] = Vector2(sole_n_x, sole_n_y)
	fm.joints["heel_n"] = Vector2(sole_n_x - 2.0, sole_n_y)
	fm.joints["toe_n"] = Vector2(sole_n_x + 3.5, sole_n_y)
	fm.joints["ankle_n"] = Vector2(sole_n_x, sole_n_y - 2.6)
	fm.joints["sole_f"] = Vector2(sole_f_x, sole_f_y)
	fm.joints["heel_f"] = Vector2(sole_f_x - 2.0, sole_f_y)
	fm.joints["toe_f"] = Vector2(sole_f_x + 3.5, sole_f_y)
	fm.joints["ankle_f"] = Vector2(sole_f_x, sole_f_y - 2.6)
	fm.joints["hand_n"] = Vector2(best_tip.x * 0.62, best_tip.y * 0.72 - 6.0) if has_brass else Vector2(6.0, -24.0)

	# Если в манифесте задан точный якорь удара (например watchman.json anchors.item_tip_impact) — учитываем его!
	if anim_name == "attack" and src_frame_idx == 1 and anchors.has("item_tip_impact"):
		var imp: Vector2 = _vec2(anchors["item_tip_impact"], Vector2.ZERO) - orig
		best_tip = imp
		has_brass = true
	# Плечо (для дуговой интерполяции шлейфа оружия в PFMotionTrail2D!)
	fm.joints["shoulder_n"] = (fm.joints["neck"] as Vector2) + Vector2(2.0, 3.0)
	fm.joints["shoulder_f"] = (fm.joints["neck"] as Vector2) + Vector2(-2.0, 3.0)

	var item_root_p: Vector2 = (fm.joints["hand_n"] as Vector2)
	fm.sockets["item_root"] = item_root_p
	fm.sockets["item_tip"] = best_tip if has_brass else Vector2(18.0, -24.0)
	fm.sockets["weapon_fx"] = fm.sockets["item_tip"]
	fm.cloth_anchors["cloak_top"] = (fm.joints["pelvis"] as Vector2) + Vector2(-3.0, -4.0)
	fm.cloth_anchors["cloak_tip"] = Vector2(foot_min_x - 3.0, -6.0)
	# Честная маркировка: все автоматически оценённые координаты помечаются как "auto_estimated" (НИКОГДА "verified"!)
	fm.annotation_source = "auto_estimated"
	for jk in fm.joints.keys():
		fm.annotation_status[String(jk)] = "auto_estimated"
	for sk in fm.sockets.keys():
		fm.annotation_status[String(sk)] = "auto_estimated"
	for ck in fm.cloth_anchors.keys():
		fm.annotation_status[String(ck)] = "auto_estimated"


## Генерирует визуальный контактный лист для проверки разметки PFSpriteFrameMeta поверх оригинальных спрайтов (v4.2 Раздел 6):
## Рисует оригинальные кадры в масштабе `scale` (nearest), накладывая суставы, сокеты, точки опоры (heel/sole/toe),
## origin/pivot и цветовую кодировку статуса достоверности (зелёный=verified, жёлтый=approximate, голубой=auto_estimated, красный=missing)!
static func render_verification_contact_sheet(
	animator: PFLayeredAnimator2D,
	clip_names: Array[String],
	scale: int = 3,
	include_flipped_sample: bool = true
) -> Image:
	if animator == null or clip_names.is_empty():
		return null
	var sc: int = clampi(scale, 1, 6)
	var cells: Array[Dictionary] = []
	var max_w: int = 48
	var max_h: int = 48
	for cn in clip_names:
		var cl: PFPixelPoseClip = animator.get_pose_clip(cn)
		if cl == null or not cl.has_sprite_frames():
			continue
		for fi in cl.sprite_frames.size():
			var fm: PFSpriteFrameMeta = cl.get_sprite_frame(fi)
			if fm == null or fm.texture == null:
				continue
			var sz: Vector2i = Vector2i(fm.texture.get_size())
			max_w = maxi(max_w, sz.x)
			max_h = maxi(max_h, sz.y)
			cells.append({"clip": cn, "frame": fi, "meta": fm, "flip": false})
			if include_flipped_sample and fi == 1 and cn in ["strike", "attack_action", "walk", "run"]:
				cells.append({"clip": cn + "(FLIP)", "frame": fi, "meta": fm, "flip": true})

	if cells.is_empty():
		return null
	var cols: int = mini(8, cells.size())
	var rows: int = int(ceilf(float(cells.size()) / float(cols)))
	var pad_x: int = 6
	var pad_top: int = 10
	var pad_bot: int = 6
	var cw: int = max_w * sc + pad_x * 2
	var ch: int = max_h * sc + pad_top + pad_bot
	var sheet := Image.create(cols * cw, rows * ch, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("#121622"))

	for idx in cells.size():
		var cinfo: Dictionary = cells[idx]
		var fm: PFSpriteFrameMeta = cinfo["meta"] as PFSpriteFrameMeta
		var flip_h: bool = bool(cinfo["flip"])
		var r: int = idx / cols
		var c: int = idx % cols
		var bx: int = c * cw
		var by: int = r * ch
		# Рамка ячейки
		_draw_img_rect_outline(sheet, bx, by, cw, ch, Color("#2a354d"))
		var src_img: Image = fm.texture.get_image()
		if src_img == null or src_img.is_empty():
			continue
		if src_img.get_format() != Image.FORMAT_RGBA8:
			src_img.convert(Image.FORMAT_RGBA8)
		var sw: int = src_img.get_width()
		var sh: int = src_img.get_height()
		var ox: int = bx + pad_x
		var oy: int = by + pad_top
		# Блитим пиксели спрайта с nearest-масштабом (с поддержкой отражённого кадра!)
		for py in sh:
			for px in sw:
				var col: Color = src_img.get_pixel(px, py)
				if col.a < 0.05:
					continue
				var dx_px: int = (sw - 1 - px) if flip_h else px
				for sy in sc:
					for sx in sc:
						sheet.set_pixel(ox + dx_px * sc + sx, oy + py * sc + sy, col)

		var orig_x: float = (float(sw) - fm.origin_px.x) if flip_h else fm.origin_px.x
		var orig_y: float = fm.origin_px.y
		var to_sheet := func(loc_right: Vector2) -> Vector2i:
			var rx: float = -loc_right.x if flip_h else loc_right.x
			return Vector2i(int(roundf(float(ox) + (orig_x + rx) * float(sc))), int(roundf(float(oy) + (orig_y + loc_right.y) * float(sc))))

		# Перекрестие origin
		var orig_pt: Vector2i = Vector2i(int(roundf(float(ox) + orig_x * float(sc))), int(roundf(float(oy) + orig_y * float(sc))))
		_draw_img_cross(sheet, orig_pt, 4, Color("#ffffff"))

		# Линия стопы heel_n -> toe_n и ось оружия item_root -> item_tip
		if fm.joints.has("heel_n") and fm.joints.has("toe_n"):
			_draw_img_line(sheet, to_sheet.call(fm.joints["heel_n"] as Vector2), to_sheet.call(fm.joints["toe_n"] as Vector2), Color("#63f5b2"))
		if fm.sockets.has("item_root") and fm.sockets.has("item_tip"):
			_draw_img_line(sheet, to_sheet.call(fm.sockets["item_root"] as Vector2), to_sheet.call(fm.sockets["item_tip"] as Vector2), Color("#ffe366"))

		# Суставы (круг/точка с цветом статуса достоверности)
		for jn in fm.joints.keys():
			var pt: Vector2i = to_sheet.call(fm.joints[jn] as Vector2)
			var col_st: Color = _status_color(fm.get_annotation_status(String(jn)))
			_draw_img_dot(sheet, pt, 2, col_st)
		# Сокеты (ромб/крест)
		for sn in fm.sockets.keys():
			var pt_s: Vector2i = to_sheet.call(fm.sockets[sn] as Vector2)
			var col_s: Color = _status_color(fm.get_annotation_status(String(sn)))
			_draw_img_cross(sheet, pt_s, 3, col_s)
		# Cloth anchors (маленький пурпурный квадрат)
		for cn_k in fm.cloth_anchors.keys():
			var pt_c: Vector2i = to_sheet.call(fm.cloth_anchors[cn_k] as Vector2)
			_draw_img_dot(sheet, pt_c, 1, Color("#e066ff"))

		# Компактный цветовой бейдж в заголовке ячейки (зелёный = есть verified сокеты, жёлтый = approximate, голубой = auto)
		var sum_d: Dictionary = fm.get_verification_summary()
		var hdr_col: Color = Color("#2ed573") if int(sum_d["verified"]) > 0 else (Color("#ffa502") if int(sum_d["approximate"]) > 0 else Color("#38d9ff"))
		var f_idx_cell: int = int(cinfo["frame"])
		for hy in range(2, 6):
			for hx in range(bx + 4, mini(sheet.get_width(), bx + 4 + (f_idx_cell + 1) * 5)):
				sheet.set_pixel(hx, by + hy, hdr_col)
		if flip_h:
			for hy in range(2, 6):
				for hx in range(bx + cw - 12, bx + cw - 4):
					sheet.set_pixel(hx, by + hy, Color("#ff6b81"))

	return sheet


static func _status_color(st: String) -> Color:
	match st:
		"verified":
			return Color("#2ed573")
		"approximate":
			return Color("#ffa502")
		"auto_estimated":
			return Color("#38d9ff")
		_:
			return Color("#ff4757")


static func _draw_img_dot(img: Image, p: Vector2i, r: int, col: Color) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var x: int = p.x + dx
			var y: int = p.y + dy
			if x >= 0 and x < w and y >= 0 and y < h:
				img.set_pixel(x, y, col)


static func _draw_img_cross(img: Image, p: Vector2i, r: int, col: Color) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	for d in range(-r, r + 1):
		if p.x + d >= 0 and p.x + d < w and p.y >= 0 and p.y < h:
			img.set_pixel(p.x + d, p.y, col)
		if p.x >= 0 and p.x < w and p.y + d >= 0 and p.y + d < h:
			img.set_pixel(p.x, p.y + d, col)


static func _draw_img_line(img: Image, a: Vector2i, b: Vector2i, col: Color) -> void:
	var steps: int = maxi(1, maxi(absi(b.x - a.x), absi(b.y - a.y)))
	var w: int = img.get_width()
	var h: int = img.get_height()
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		var x: int = int(roundf(lerpf(float(a.x), float(b.x), t)))
		var y: int = int(roundf(lerpf(float(a.y), float(b.y), t)))
		if x >= 0 and x < w and y >= 0 and y < h:
			img.set_pixel(x, y, col)


static func _draw_img_rect_outline(img: Image, x0: int, y0: int, rw: int, rh: int, col: Color) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	for x in range(x0, mini(w, x0 + rw)):
		if y0 >= 0 and y0 < h:
			img.set_pixel(x, y0, col)
		if y0 + rh - 1 >= 0 and y0 + rh - 1 < h:
			img.set_pixel(x, y0 + rh - 1, col)
	for y in range(y0, mini(h, y0 + rh)):
		if x0 >= 0 and x0 < w:
			img.set_pixel(x0, y, col)
		if x0 + rw - 1 >= 0 and x0 + rw - 1 < w:
			img.set_pixel(x0 + rw - 1, y, col)


static func _vec2i(v: Variant, def: Vector2i) -> Vector2i:
	if v is Array and (v as Array).size() >= 2:
		return Vector2i(int((v as Array)[0]), int((v as Array)[1]))
	return def


static func _vec2(v: Variant, def: Vector2) -> Vector2:
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float((v as Array)[0]), float((v as Array)[1]))
	return def
