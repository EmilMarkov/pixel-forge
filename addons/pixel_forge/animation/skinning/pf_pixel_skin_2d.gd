@tool
class_name PFPixelSkin2D
extends Node2D
## Боевой рендерер Pixel Skinning System (Модуль 2.0):
## Растеризует многослойную анатомию (капсулы, сапоги, плащ, 3-ракурсные пиксельные головы,
## оружие и дуги смаза) в 1:1 SubViewport, а затем накладывает на GPU:
## - Единую 1px селективную обводку (selout);
## - Динамическое переосвещение силуэта (relight: тёплый ключ + холодный контровой);
## - Процедурную карту нормалей для цветных ламп PFLight2D;
## - Встроенную вспышку удара (hit flash), телеграф атаки и Onion Skin!

const SKIN_SHADER := "res://addons/pixel_forge/shaders/pf_pixel_skin.gdshader"

@export_enum("custom", "bell_tuner", "cathedral_watchman", "hollow_wanderer", "iron_sentinel") var profile_preset: String = "bell_tuner":
	set(v):
		profile_preset = v
		if v != "custom":
			profile = PFRigProfile.builtin(v)
			_apply_profile()

@export var profile: PFRigProfile = null:
	set(v):
		profile = v
		_apply_profile()

@export var skeleton_path: NodePath = NodePath("")

@export_group("Pixel Outline & Relight")
@export_range(0.0, 1.0, 0.05) var selout_lit_mix: float = 0.46:
	set(v):
		selout_lit_mix = v
		_sync_shader()

@export_range(0.0, 0.6, 0.02) var relight_key_amt: float = 0.24:
	set(v):
		relight_key_amt = v
		_sync_shader()

@export_range(0.0, 0.7, 0.02) var relight_rim_amt: float = 0.30:
	set(v):
		relight_rim_amt = v
		_sync_shader()

@export var onion_skin_enabled: bool = false:
	set(v):
		onion_skin_enabled = v
		if _ghost_prev != null:
			_ghost_prev.visible = v

var _skeleton: PFPixelSkeleton2D = null
var _viewport: SubViewport = null
var _canvas: _PFSkinCanvas = null
var _out_sprite: Sprite2D = null
var _mat: ShaderMaterial = null
var _ghost_prev: Sprite2D = null
var _ghost_mat: ShaderMaterial = null
var _head_cache: Dictionary = {}

var _flash_amount: float = 0.0
var _flash_color: Color = Color("#fff5db")
var _telegraph_amount: float = 0.0
var _telegraph_color: Color = Color("#f23c38")
var _ghost_amount: float = 0.0
var _ghost_color: Color = Color(0.42, 0.84, 0.78, 0.58)
var _prev_snapshot_tex: ImageTexture = null
var _snapshot_tick: int = 0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if profile == null:
		profile = PFRigProfile.builtin(profile_preset if profile_preset != "custom" else "bell_tuner")
	_ensure_pipeline()
	_bind_skeleton()
	_apply_profile()


func get_skeleton() -> PFPixelSkeleton2D:
	if _skeleton == null or not is_instance_valid(_skeleton):
		_bind_skeleton()
	return _skeleton


func get_output_sprite() -> Sprite2D:
	return _out_sprite


func get_shader_material() -> ShaderMaterial:
	return _mat


func set_facing_left(left: bool) -> void:
	var sk: PFPixelSkeleton2D = get_skeleton()
	if sk != null:
		sk.facing_left = left
	if _out_sprite != null:
		_out_sprite.flip_h = left
	if _mat != null:
		_mat.set_shader_parameter("facing_sign", -1.0 if left else 1.0)


func set_flash(amount: float, color: Color = Color("#fff5db")) -> void:
	_flash_amount = clampf(amount, 0.0, 1.0)
	_flash_color = color
	if _mat != null:
		_mat.set_shader_parameter("flash_amount", _flash_amount)
		_mat.set_shader_parameter("flash_color", _flash_color)


func set_telegraph(amount: float, color: Color = Color("#f23c38")) -> void:
	_telegraph_amount = clampf(amount, 0.0, 1.0)
	_telegraph_color = color
	if _mat != null:
		_mat.set_shader_parameter("telegraph_amount", _telegraph_amount)
		_mat.set_shader_parameter("telegraph_color", _telegraph_color)


func set_ghost(amount: float, color: Color = Color(0.42, 0.84, 0.78, 0.58)) -> void:
	_ghost_amount = clampf(amount, 0.0, 1.0)
	_ghost_color = color
	if _mat != null:
		_mat.set_shader_parameter("ghost_amount", _ghost_amount)
		_mat.set_shader_parameter("ghost_color", _ghost_color)


func _ensure_pipeline() -> void:
	if _viewport == null:
		_viewport = SubViewport.new()
		_viewport.name = "_SkinViewport"
		_viewport.transparent_bg = true
		_viewport.disable_3d = true
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
		_viewport.msaa_2d = Viewport.MSAA_DISABLED
		_viewport.snap_2d_transforms_to_pixel = false
		add_child(_viewport)

	if _canvas == null:
		_canvas = _PFSkinCanvas.new()
		_canvas.name = "_SkinCanvas"
		_canvas.owner_skin = self
		_viewport.add_child(_canvas)

	if _ghost_prev == null:
		_ghost_prev = Sprite2D.new()
		_ghost_prev.name = "_OnionPrev"
		_ghost_prev.centered = false
		_ghost_prev.visible = onion_skin_enabled
		PFGrid.apply_nearest(_ghost_prev)
		_ghost_mat = PFShaderUtil.make_material(SKIN_SHADER)
		if _ghost_mat != null:
			_ghost_mat.set_shader_parameter("ghost_amount", 1.0)
			_ghost_mat.set_shader_parameter("ghost_color", Color(0.32, 0.88, 1.0, 0.42))
		_ghost_prev.material = _ghost_mat
		add_child(_ghost_prev)

	if _out_sprite == null:
		_out_sprite = Sprite2D.new()
		_out_sprite.name = "_SkinOutput"
		_out_sprite.centered = false
		PFGrid.apply_nearest(_out_sprite)
		_mat = PFShaderUtil.make_material(SKIN_SHADER)
		_out_sprite.material = _mat
		add_child(_out_sprite)

	_out_sprite.texture = _viewport.get_texture()


func _bind_skeleton() -> void:
	if skeleton_path != NodePath("") and has_node(skeleton_path):
		_skeleton = get_node(skeleton_path) as PFPixelSkeleton2D
	if _skeleton == null:
		for ch in get_children():
			if ch is PFPixelSkeleton2D:
				_skeleton = ch as PFPixelSkeleton2D
				break
	if _skeleton == null and get_parent() != null:
		for sib in get_parent().get_children():
			if sib is PFPixelSkeleton2D:
				_skeleton = sib as PFPixelSkeleton2D
				break
	if _skeleton == null:
		_skeleton = PFPixelSkeleton2D.new()
		_skeleton.name = "_AutoSkeleton"
		_skeleton.profile = profile
		add_child(_skeleton)


func _apply_profile() -> void:
	if profile == null:
		return
	_head_cache.clear()
	if _skeleton != null:
		_skeleton.profile = profile
	if _viewport != null:
		_viewport.size = profile.canvas_size
	if _out_sprite != null:
		_out_sprite.offset = -profile.origin_px
	if _ghost_prev != null:
		_ghost_prev.offset = -profile.origin_px
	_sync_shader()
	if _canvas != null:
		_canvas.queue_redraw()


func _sync_shader() -> void:
	if _mat == null or profile == null:
		return
	_mat.set_shader_parameter("outline_color", profile.outline_color)
	_mat.set_shader_parameter("selout_lit_mix", selout_lit_mix)
	_mat.set_shader_parameter("relight_key_amt", relight_key_amt)
	_mat.set_shader_parameter("relight_rim_amt", relight_rim_amt)
	_mat.set_shader_parameter("flash_amount", _flash_amount)
	_mat.set_shader_parameter("flash_color", _flash_color)
	_mat.set_shader_parameter("telegraph_amount", _telegraph_amount)
	_mat.set_shader_parameter("telegraph_color", _telegraph_color)
	_mat.set_shader_parameter("ghost_amount", _ghost_amount)
	_mat.set_shader_parameter("ghost_color", _ghost_color)


func _process(_delta: float) -> void:
	var sk: PFPixelSkeleton2D = get_skeleton()
	if sk == null or _canvas == null or _out_sprite == null:
		return
	_out_sprite.flip_h = sk.facing_left
	if _mat != null:
		_mat.set_shader_parameter("facing_sign", -1.0 if sk.facing_left else 1.0)
	_canvas.queue_redraw()

	if onion_skin_enabled and _ghost_prev != null and _viewport != null:
		_snapshot_tick += 1
		if (_snapshot_tick % 4) == 0:
			var vtex: Texture2D = _viewport.get_texture()
			if vtex != null:
				var img: Image = vtex.get_image()
				if img != null and not img.is_empty():
					_prev_snapshot_tex = ImageTexture.create_from_image(img)
					_ghost_prev.texture = _prev_snapshot_tex
					_ghost_prev.flip_h = sk.facing_left
					_ghost_prev.position = Vector2(-5.0 if not sk.facing_left else 5.0, 0.0)
		_ghost_prev.visible = _prev_snapshot_tex != null
	elif _ghost_prev != null:
		_ghost_prev.visible = false


# ============================================================================== 3-РАКУРСНЫЕ ПИКСЕЛЬНЫЕ ГОЛОВЫ (без искажения поворотом!)
func get_head_texture(angle_key: String, blink: bool) -> ImageTexture:
	var cache_key := "%d|%s|%d" % [profile.head_style, angle_key, 1 if blink else 0]
	if _head_cache.has(cache_key):
		return _head_cache[cache_key] as ImageTexture

	if angle_key == "fwd" and profile.custom_head_fwd != null:
		return profile.custom_head_fwd as ImageTexture
	if angle_key == "up" and profile.custom_head_up != null:
		return profile.custom_head_up as ImageTexture
	if angle_key == "down" and profile.custom_head_down != null:
		return profile.custom_head_down as ImageTexture

	var rows: Array[String] = _head_ascii_rows(profile.head_style, angle_key)
	var h: int = rows.size()
	var w: int = rows[0].length()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cmap: Dictionary = {
		"h": profile.hair_light,
		"H": profile.hair_mid,
		"D": profile.hair_dark,
		"S": profile.skin_light,
		"s": profile.skin_mid,
		"k": profile.skin_dark,
		"W": profile.skin_light if blink else Color("#fff4e0"),
		"e": profile.skin_dark if blink else Color("#18121a"),
		"b": profile.hair_dark,
		"m": Color("#9a5a50"),
		"C": profile.coat_mid,
		"c": profile.coat_light,
		"d": profile.coat_dark,
		"G": profile.metal_light,
		"g": profile.metal_mid,
		"T": profile.trim_color,
		"A": profile.accent_color,
	}
	for y in h:
		var rstr: String = rows[y]
		for x in rstr.length():
			var ch: String = rstr.substr(x, 1)
			if cmap.has(ch):
				img.set_pixel(x, y, cmap[ch] as Color)
	var tex := ImageTexture.create_from_image(img)
	_head_cache[cache_key] = tex
	return tex


func _head_ascii_rows(style: int, angle_key: String) -> Array[String]:
	if style == 1:
		# Дозорный колокольни: фуражка с козырьком, латунной кокардой и тенью над глазами
		return [
			"..dCCCCG...",
			".dCCCcCGc..",
			".dCCCCCCc..",
			"ddddTTTTddd",
			".dHHHsbbSS.",
			".dHHsSeWSS.",
			"..dHsSSSSS.",
			"...dkSSsm..",
			"....kssS...",
			"....kss....",
		]
	elif style == 2:
		# Скиталец в капюшоне
		return [
			"..dCCCCC...",
			".dCCcccCC..",
			"dCCcCCCCC..",
			"dCCddHHdC..",
			"dCCdA.AdC..",
			"dCCdddddC..",
			".dTTTTTT...",
			"..dTTTT....",
			"...dTT.....",
		]
	elif style == 3:
		# Железный страж (шлем с гребнем и визором)
		return [
			"...GGGG....",
			"..cCCCCd...",
			".cCCccCCd..",
			".cCCCCCCd..",
			".cCCAAAAd..",
			".cCCdddd...",
			"..cCCCCd...",
			"...dCCd....",
			"....dd.....",
		]
	# Стиль 0: Настройщик колоколов (3 ракурса как на модельном листе Миры!)
	if angle_key == "down":
		return [
			"..DHHHHH...",
			".DHhhhhHHH.",
			"DHhhHHHHHHH",
			"DHHHHHHHHHH",
			".DHHHHHHSSS",
			".DHHDHsSbbS",
			"..DDDHsSSeS",
			"....DHkSSSm",
			".....HksSS.",
			".....kss...",
		]
	elif angle_key == "up":
		return [
			"..DHHHH....",
			".DHhhHHHS..",
			"DHhhHHbbSS.",
			"DHhHHHHeWSS",
			"DHHHHHsSSSm",
			"DHHHHHsSSSS",
			".DHHDHkkSS.",
			".DD...kksS.",
			"......kks..",
			"......kss..",
		]
	return [
		"...DHHHH...",
		".DHhhhHHH..",
		"DHhhHHHHHH.",
		"DHHHHHHSSS.",
		"DHHHHsbbbS.",
		"DHHDHSSeWS.",
		".DHDHsSSSS.",
		".DD.HkSSSm.",
		"....HksSS..",
		".....kss...",
	]


# ============================================================================== ВНУТРЕННИЙ ХОЛСТ СКИННИНГА (1:1 В SUBVIEWPORT)
class _PFSkinCanvas extends Node2D:
	var owner_skin: PFPixelSkin2D = null

	func _draw() -> void:
		if owner_skin == null or owner_skin.profile == null:
			return
		var sk: PFPixelSkeleton2D = owner_skin.get_skeleton()
		if sk == null or sk.joints.is_empty():
			return
		var prof: PFRigProfile = owner_skin.profile
		var p: PFPixelPose = sk.current_pose if sk.current_pose != null else PFPixelPose.new()
		var j: Dictionary = sk.joints

		var pelvis: Vector2 = j["pelvis"] as Vector2
		var up_pelvis: Vector2 = j["upper_pelvis"] as Vector2
		var neck: Vector2 = j["neck"] as Vector2
		var fw: Vector2 = j["fw"] as Vector2
		var up: Vector2 = j["up"] as Vector2
		var sh_n: Vector2 = j["shoulder_n"] as Vector2
		var el_n: Vector2 = j["elbow_n"] as Vector2
		var ha_n: Vector2 = j["hand_n"] as Vector2
		var sh_f: Vector2 = j["shoulder_f"] as Vector2
		var el_f: Vector2 = j["elbow_f"] as Vector2
		var ha_f: Vector2 = j["hand_f"] as Vector2
		var hip_n: Vector2 = j["hip_n"] as Vector2
		var kn_n: Vector2 = j["knee_n"] as Vector2
		var an_n: Vector2 = j["ankle_n"] as Vector2
		var hip_f: Vector2 = j["hip_f"] as Vector2
		var kn_f: Vector2 = j["knee_f"] as Vector2
		var an_f: Vector2 = j["ankle_f"] as Vector2

		# 1. Дальняя рука (за телом, на тон темнее)
		_draw_capsule(sh_f, el_f, prof.r_upper_arm, prof.r_forearm, prof.coat_far, prof.coat_dark)
		_draw_capsule(el_f, ha_f, prof.r_forearm, prof.r_forearm * 0.9, prof.leather_dark, prof.leather_mid)
		if prof.has_bracelet and p.accent_glow > 0.05:
			var glow_col: Color = prof.accent_color.lightened(clampf(p.accent_glow * 0.28, 0.0, 0.5))
			draw_rect(Rect2(PFGrid.snap_vec2(ha_f) - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), glow_col)

		# 2. Предмет за телом (если item_front == false)
		if p.item_hand != 3 and not p.item_front:
			_draw_weapon(j, p, prof)

		# 3. Дальняя нога + сапог
		_draw_capsule(hip_f, kn_f, prof.r_thigh, prof.r_shin, prof.cloth_dark, prof.cloth_mid)
		_draw_capsule(kn_f, an_f, prof.r_shin, prof.r_boot * 0.85, prof.leather_dark, prof.leather_mid)
		_draw_boot(an_f, float(j["foot_deg_f"]), prof.leather_dark, prof.leather_mid)

		# 4. Развевающаяся задняя пола плаща (мягкий 4-звенный скиннинг + светлый кант!)
		if prof.has_coat_tail:
			_draw_coat_tail(sk.get_coat_points_canvas(), prof)

		# 5. Ближняя нога + сапог с отворотом
		_draw_capsule(hip_n, kn_n, prof.r_thigh, prof.r_shin, prof.cloth_mid, prof.cloth_light)
		_draw_capsule(kn_n, an_n, prof.r_shin, prof.r_boot * 0.88, prof.leather_mid, prof.leather_light)
		_draw_boot(an_n, float(j["foot_deg_n"]), prof.leather_mid, prof.leather_light)

		# 6. Торс / вощёный плащ / пелерина / ремень с пряжкой / сумка
		_draw_torso(up_pelvis, fw, up, prof)

		# 7. Голова (3-ракурсная чёткая пиксельная маска) + динамический пучок волос
		var rel_head: float = float(j["lean_deg"]) - float(j["head_deg"])
		var h_key: String = "down" if rel_head > 14.0 else ("up" if rel_head < -12.0 else "fwd")
		var h_tex: ImageTexture = owner_skin.get_head_texture(h_key, p.blink)
		var head_origin: Vector2 = PFGrid.snap_vec2(neck - Vector2(6.0, 9.5))
		draw_texture(h_tex, head_origin)

		if prof.head_style == 0:
			var hlag: Vector2 = j["hair_lag"] as Vector2
			var bun_p: Vector2 = PFGrid.snap_vec2(neck + Vector2(-5.5 - hlag.x * 0.6, -7.2 + hlag.y * 0.5))
			draw_circle(bun_p, 2.4, prof.hair_mid)
			draw_rect(Rect2(bun_p + Vector2(-1.0, -2.0), Vector2(2.0, 1.0)), prof.hair_light)

		# 8. Тонкая внутренняя тень-разделитель под ближней рукой + ближняя рука и перчатка
		_draw_capsule(sh_n + Vector2(0.0, 0.8), el_n + Vector2(0.0, 0.8), prof.r_upper_arm + 0.35, prof.r_forearm + 0.35, prof.coat_far, prof.coat_far)
		_draw_capsule(sh_n, el_n, prof.r_upper_arm, prof.r_forearm, prof.coat_mid, prof.coat_light)
		_draw_capsule(el_n, ha_n, prof.r_forearm, prof.r_forearm * 0.92, prof.leather_mid, prof.leather_light)

		# 9. Предмет и дуга смаза на переднем плане
		if p.item_hand != 3 and p.item_front:
			_draw_weapon(j, p, prof)
			if p.smear_alpha > 0.08:
				_draw_smear_arc(j, p, prof)

	func _draw_capsule(a: Vector2, b: Vector2, r0: float, r1: float, base_col: Color, lit_col: Color) -> void:
		var d: Vector2 = b - a
		var l: float = d.length()
		if l < 0.05:
			draw_circle(a, r0, base_col)
			return
		var n: Vector2 = Vector2(-d.y, d.x) / l
		var poly := PackedVector2Array([
			a + n * r0,
			b + n * r1,
			b - n * r1,
			a - n * r0,
		])
		draw_colored_polygon(poly, base_col)
		draw_circle(a, r0, base_col)
		draw_circle(b, r1, base_col)
		# Верхне-передняя полоса освещённого объёма
		var lit_side: float = 1.0 if (n.x * 0.55 - n.y) >= 0.0 else -1.0
		var lit_poly := PackedVector2Array([
			a + n * (r0 * lit_side),
			b + n * (r1 * lit_side),
			b + n * (r1 * 0.1 * lit_side),
			a + n * (r0 * 0.1 * lit_side),
		])
		draw_colored_polygon(lit_poly, lit_col)

	func _draw_boot(ankle: Vector2, foot_deg: float, dark_c: Color, mid_c: Color) -> void:
		var r: float = deg_to_rad(foot_deg)
		var fdir := Vector2(cos(r), sin(r))
		var down := Vector2(-sin(r), cos(r))
		var pts := PackedVector2Array([
			ankle - fdir * 1.8 - down * 0.4,
			ankle + fdir * 1.6 - down * 0.4,
			ankle + fdir * 4.2 + down * 1.5,
			ankle + fdir * 4.4 + down * 2.6,
			ankle - fdir * 2.0 + down * 2.6,
		])
		draw_colored_polygon(pts, dark_c)
		var top_pts := PackedVector2Array([
			ankle - fdir * 1.2 - down * 0.3,
			ankle + fdir * 1.5 - down * 0.3,
			ankle + fdir * 3.6 + down * 1.2,
			ankle - fdir * 1.2 + down * 1.1,
		])
		draw_colored_polygon(top_pts, mid_c)

	func _draw_coat_tail(pts: PackedVector2Array, prof: PFRigProfile) -> void:
		if pts.size() < 4:
			return
		var w_vals: Array[float] = [3.4, 3.8, 4.3, 4.8]
		for i in range(3):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var w0: float = w_vals[i]
			var w1: float = w_vals[i + 1]
			var q := PackedVector2Array([
				a + Vector2(-w0 * 0.65, 0.0),
				a + Vector2(w0 * 0.45, 0.0),
				b + Vector2(w1 * 0.45, 0.0),
				b + Vector2(-w1 * 0.65, 0.0),
			])
			if absf((q[1] - q[0]).cross(q[2] - q[0])) > 0.2:
				draw_colored_polygon(PackedVector2Array([q[0], q[1], q[2]]), prof.coat_dark if i > 0 else prof.coat_mid)
			if absf((q[2] - q[0]).cross(q[3] - q[0])) > 0.2:
				draw_colored_polygon(PackedVector2Array([q[0], q[2], q[3]]), prof.coat_dark)
			# Светлый кант вдоль заднего борта плаща
			draw_line(a + Vector2(-w0 * 0.55, 0.0), b + Vector2(-w1 * 0.55, 0.0), prof.trim_color, 1.0)

	func _draw_torso(up_pelvis: Vector2, fw: Vector2, up: Vector2, prof: PFRigProfile) -> void:
		var ht: float = prof.torso_half_top
		var hb: float = prof.torso_half_bot
		var top_y: float = prof.neck_local.y - 0.6
		var coat_poly := PackedVector2Array([
			up_pelvis - fw * (hb + 0.6) - up * 2.5,
			up_pelvis + fw * (hb + 0.4) - up * 2.0,
			up_pelvis + fw * ht + up * top_y,
			up_pelvis - fw * ht + up * top_y,
		])
		draw_colored_polygon(coat_poly, prof.coat_mid)

		# Передняя освещённая сторона куртки/шинели
		var front_poly := PackedVector2Array([
			up_pelvis + fw * 0.2 - up * 2.0,
			up_pelvis + fw * (hb + 0.4) - up * 2.0,
			up_pelvis + fw * ht + up * top_y,
			up_pelvis + fw * 0.2 + up * top_y,
		])
		draw_colored_polygon(front_poly, prof.coat_light)

		# Пелерина на плечах (фирменный силуэт «Ниже звона»)
		if prof.has_capelet:
			var cape_poly := PackedVector2Array([
				up_pelvis - fw * (ht + 1.4) + up * (top_y - 4.2),
				up_pelvis + fw * (ht + 0.5) + up * (top_y - 3.6),
				up_pelvis + fw * (ht + 0.2) + up * top_y,
				up_pelvis - fw * (ht + 0.8) + up * top_y,
			])
			draw_colored_polygon(cape_poly, prof.coat_light)
			draw_line(cape_poly[0], cape_poly[1], prof.trim_color, 1.0)

		# Светлый вертикальный кант борта
		draw_line(
			up_pelvis + fw * (hb + 0.1) - up * 1.8,
			up_pelvis + fw * (ht - 0.2) + up * (top_y - 1.0),
			prof.trim_color,
			1.0
		)

		# Кожаный пояс + латунная пряжка + сумка с инструментами сзади
		var belt_l: Vector2 = up_pelvis - fw * (hb + 0.6) + up * 1.2
		var belt_r: Vector2 = up_pelvis + fw * (hb + 0.6) + up * 1.2
		draw_line(belt_l, belt_r, prof.leather_dark, 2.2)
		var buckle: Vector2 = up_pelvis + fw * 1.4 + up * 1.2
		draw_rect(Rect2(PFGrid.snap_vec2(buckle) - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), prof.metal_light)
		var pouch: Vector2 = up_pelvis - fw * (hb + 1.2) - up * 0.8
		draw_rect(Rect2(PFGrid.snap_vec2(pouch) - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), prof.leather_mid)

	func _draw_weapon(j: Dictionary, p: PFPixelPose, prof: PFRigProfile) -> void:
		var root_p: Vector2 = j["item_root"] as Vector2
		var tip_p: Vector2 = j["item_tip"] as Vector2
		var dir: Vector2 = (tip_p - root_p).normalized() if tip_p.distance_squared_to(root_p) > 0.1 else Vector2.DOWN
		var perp := Vector2(-dir.y, dir.x)

		if prof.weapon_style == 0:
			# Бронзовая двузубая вилка-настройщик!
			var fork_base: Vector2 = root_p.lerp(tip_p, 0.56)
			draw_line(root_p, fork_base, prof.metal_mid, 2.0)
			draw_line(root_p, fork_base, prof.metal_light, 1.0)
			draw_circle(fork_base, 1.8, prof.metal_dark)
			draw_line(fork_base + perp * 2.0, tip_p + perp * 2.2, prof.metal_light, 1.4)
			draw_line(fork_base - perp * 2.0, tip_p - perp * 2.2, prof.metal_mid, 1.4)
			draw_line(fork_base - perp * 2.0, fork_base + perp * 2.0, prof.metal_mid, 1.6)
			if p.accent_glow > 0.7:
				draw_circle(tip_p, 1.5, prof.accent_color.lightened(0.3))
		elif prof.weapon_style == 1:
			# Тяжёлая бронзовая колотушка Дозорного
			var head_c: Vector2 = root_p.lerp(tip_p, 0.82)
			draw_line(root_p, head_c, prof.leather_mid, 2.0)
			draw_circle(head_c, 3.6, prof.metal_dark)
			draw_circle(head_c - Vector2(0.5, 0.6), 2.8, prof.metal_mid)
			draw_circle(head_c - Vector2(1.0, 1.0), 1.4, prof.metal_light)
		elif prof.weapon_style == 2:
			# Стальной клинок с гардой
			var guard_p: Vector2 = root_p.lerp(tip_p, 0.24)
			draw_line(root_p, guard_p, prof.leather_dark, 2.0)
			draw_line(guard_p - perp * 3.0, guard_p + perp * 3.0, prof.metal_light, 1.5)
			var blade := PackedVector2Array([
				guard_p + perp * 1.4,
				guard_p - perp * 1.4,
				tip_p,
			])
			draw_colored_polygon(blade, prof.metal_mid)
			draw_line(guard_p + perp * 0.5, tip_p, prof.metal_light, 1.0)

	func _draw_smear_arc(j: Dictionary, p: PFPixelPose, prof: PFRigProfile) -> void:
		var pivot: Vector2 = j["shoulder_n"] as Vector2
		var tip: Vector2 = j["item_tip"] as Vector2
		var outer_r: float = clampf(pivot.distance_to(tip), 15.0, 28.0)
		var cur_ang: float = float(j["item_angle_deg"])
		var sweep: float = p.smear_arc_deg * 0.92
		var steps: int = 10
		var outer_pts := PackedVector2Array()
		var inner_pts := PackedVector2Array()
		for i in range(steps + 1):
			var u: float = float(i) / float(steps)
			var ang: float = cur_ang + sweep * (1.0 - u)
			var d: Vector2 = PFPixelSkeleton2D.adir(ang)
			# Изящный серп-полумесяц: острый на обоих концах, тонкий и динамичный по дуге
			var thick_profile: float = pow(sin(u * PI), 1.35)
			var r_out: float = outer_r * (0.94 + 0.06 * u)
			var r_in: float = lerpf(r_out - 0.5, r_out * 0.72, thick_profile)
			outer_pts.append(pivot + d * r_out)
			inner_pts.append(pivot + d * r_in)

		var col_tail := prof.smear_color
		var col_hi := Color("#fff8de")
		for i in range(steps):
			var a: Vector2 = outer_pts[i]
			var b: Vector2 = outer_pts[i + 1]
			var c: Vector2 = inner_pts[i + 1]
			var d_pt: Vector2 = inner_pts[i]
			var col_seg: Color = col_tail if i < steps - 3 else col_hi
			if absf((b - a).cross(c - a)) > 0.2:
				draw_colored_polygon(PackedVector2Array([a, b, c]), col_seg)
			if absf((c - a).cross(d_pt - a)) > 0.2:
				draw_colored_polygon(PackedVector2Array([a, c, d_pt]), col_seg)
