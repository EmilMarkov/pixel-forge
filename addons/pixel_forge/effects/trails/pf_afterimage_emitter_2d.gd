@tool
class_name PFAfterimageEmitter2D
extends Node2D
## 3.3 Advanced Trails 2D — Генератор пиксельных Afterimage-силуэтов.
## Работает в двух режимах без GPU->CPU readback:
## 1) PFPixelSkin2D: снимает мгновенный замороженный снимок позы скелета в мировых координатах
##    и рисует пикселизированный силуэт с градиентом и Bayer-растворением;
## 2) Sprite2D / AnimatedSprite2D: пул спрайтов-призраков с шейдером pf_pixel_trail.gdshader
##    (укрупнение пикселей 1->3px, 3-цветный градиент и Bayer 4x4 растворение).

const TRAIL_SHADER := "res://addons/pixel_forge/shaders/pf_pixel_trail.gdshader"

@export_enum("custom", "jade_dash_ghost", "crimson_blood_echo", "golden_resonance_arc", "shadow_blade_ribbon", "comet_energy_tail") var preset_name: String = "jade_dash_ghost":
	set(v):
		preset_name = v
		if v != "custom":
			PFTrailPreset.builtin(v).apply_to(self)

@export var target_path: NodePath = NodePath("")
@export var emitting: bool = false
@export_range(4, 32, 1) var max_ghosts: int = 12
@export_range(0.05, 1.5, 0.01) var ghost_lifetime: float = 0.26
@export_range(0.01, 0.25, 0.005) var emit_interval_sec: float = 0.032
@export_range(0.0, 48.0, 1.0) var min_distance_px: float = 7.0

@export_group("Pixelation & Dissolve")
@export_range(1.0, 4.0, 1.0) var pixelate_start_px: float = 1.0
@export_range(1.0, 6.0, 1.0) var pixelate_end_px: float = 3.0
@export_range(0.0, 1.0, 0.05) var dissolve_strength: float = 0.88
@export_range(0.1, 1.0, 0.05) var base_opacity: float = 0.72
@export var unshaded: bool = true

@export_group("Color Gradient")
@export var color_start: Color = Color("#d8fff8")
@export var color_mid: Color = Color("#58dcd0")
@export var color_end: Color = Color("#244c7c")

@export_group("Editor Preview")
@export var editor_preview: bool = false

var _target_skin: PFPixelSkin2D = null
var _target_sprite: Sprite2D = null
var _target_anim_sprite: AnimatedSprite2D = null

var _skin_ghosts: Array[Dictionary] = []
var _sprite_pool: Array[Dictionary] = []
var _emit_timer: float = 0.0
var _last_spawn_world: Vector2 = Vector2(INF, INF)


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if unshaded:
		var m := CanvasItemMaterial.new()
		m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = m
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFTrailPreset.builtin(preset_name).apply_to(self)
	_bind_target()


func bind_target(node: Node) -> void:
	_target_skin = node as PFPixelSkin2D
	_target_sprite = node as Sprite2D
	_target_anim_sprite = node as AnimatedSprite2D


func _bind_target() -> void:
	if _target_skin != null and is_instance_valid(_target_skin):
		return
	if _target_sprite != null and is_instance_valid(_target_sprite):
		return
	if _target_anim_sprite != null and is_instance_valid(_target_anim_sprite):
		return

	var candidate: Node = null
	if target_path != NodePath("") and has_node(target_path):
		candidate = get_node(target_path)
	elif get_parent() != null:
		for sib in get_parent().get_children():
			if sib is PFPixelSkin2D:
				candidate = sib
				break
		if candidate == null:
			for sib in get_parent().get_children():
				if sib is Sprite2D or sib is AnimatedSprite2D:
					candidate = sib
					break
		if candidate == null and (get_parent() is Sprite2D or get_parent() is AnimatedSprite2D):
			candidate = get_parent()

	if candidate != null:
		bind_target(candidate)


func set_emitting(on: bool) -> void:
	if on and not emitting:
		_emit_timer = emit_interval_sec
		_last_spawn_world = Vector2(INF, INF)
	emitting = on


func spawn_ghost() -> bool:
	_bind_target()
	var tex: Texture2D = null
	var flip_h := false
	var flip_v := false
	var centered := true
	var offset := Vector2.ZERO
	var region_en := false
	var region_rect := Rect2()
	var wpos := global_position
	var wrot := global_rotation
	var wscale := global_scale

	if _target_skin != null and is_instance_valid(_target_skin):
		var ov_tex: Texture2D = _target_skin.get_active_override_frame_texture()
		if ov_tex != null:
			var ov_orig: Vector2 = _target_skin.get_active_override_frame_origin()
			var fsz: Vector2 = ov_tex.get_size()
			var sk: PFPixelSkeleton2D = _target_skin.get_skeleton()
			flip_h = sk != null and sk.facing_left
			centered = false
			offset = Vector2(-(fsz.x - ov_orig.x), -ov_orig.y) if flip_h else Vector2(-ov_orig.x, -ov_orig.y)
			tex = ov_tex
			wpos = _target_skin.global_position
			wrot = _target_skin.global_rotation
			wscale = _target_skin.global_scale
		else:
			var snap: Dictionary = _target_skin.get_silhouette_snapshot()
			if snap.is_empty():
				return false
			snap["age"] = 0.0
			snap["life"] = maxf(0.05, ghost_lifetime)
			snap["seed"] = randf_range(0.0, 100.0)
			_skin_ghosts.append(snap)
			while _skin_ghosts.size() > max_ghosts:
				_skin_ghosts.pop_front()
			_last_spawn_world = snap["world_origin"] as Vector2
			queue_redraw()
			return true

	if tex == null and _target_sprite != null and is_instance_valid(_target_sprite) and _target_sprite.texture != null:
		tex = _target_sprite.texture
		flip_h = _target_sprite.flip_h
		flip_v = _target_sprite.flip_v
		centered = _target_sprite.centered
		offset = _target_sprite.offset
		region_en = _target_sprite.region_enabled
		region_rect = _target_sprite.region_rect
		wpos = _target_sprite.global_position
		wrot = _target_sprite.global_rotation
		wscale = _target_sprite.global_scale
	elif _target_anim_sprite != null and is_instance_valid(_target_anim_sprite) and _target_anim_sprite.sprite_frames != null:
		tex = _target_anim_sprite.sprite_frames.get_frame_texture(_target_anim_sprite.animation, _target_anim_sprite.frame)
		flip_h = _target_anim_sprite.flip_h
		flip_v = _target_anim_sprite.flip_v
		centered = _target_anim_sprite.centered
		offset = _target_anim_sprite.offset
		wpos = _target_anim_sprite.global_position
		wrot = _target_anim_sprite.global_rotation
		wscale = _target_anim_sprite.global_scale

	if tex == null:
		return false

	var slot: Dictionary = _acquire_sprite_slot()
	var sp: Sprite2D = slot["sprite"] as Sprite2D
	sp.texture = tex
	sp.flip_h = flip_h
	sp.flip_v = flip_v
	sp.centered = centered
	sp.offset = offset
	sp.region_enabled = region_en
	sp.region_rect = region_rect
	sp.global_position = PFGrid.snap_vec2(wpos)
	sp.global_rotation = wrot
	sp.global_scale = wscale
	sp.visible = true
	slot["active"] = true
	slot["age"] = 0.0
	slot["life"] = maxf(0.05, ghost_lifetime)
	slot["world_pos"] = PFGrid.snap_vec2(wpos)
	_last_spawn_world = wpos
	return true


func _acquire_sprite_slot() -> Dictionary:
	for s in _sprite_pool:
		if not bool(s["active"]):
			return s
	if _sprite_pool.size() >= max_ghosts:
		var oldest: Dictionary = _sprite_pool[0]
		var max_a: float = -1.0
		for s in _sprite_pool:
			if float(s["age"]) > max_a:
				max_a = float(s["age"])
				oldest = s
		return oldest

	var sp := Sprite2D.new()
	sp.name = "_GhostStamp%d" % _sprite_pool.size()
	sp.top_level = true
	sp.z_index = z_index - 1
	PFGrid.apply_nearest(sp)
	var mat: ShaderMaterial = PFShaderUtil.make_material(TRAIL_SHADER)
	if mat != null:
		mat.set_shader_parameter("trail_mode", 0)
	sp.material = mat
	add_child(sp)
	var entry := {"sprite": sp, "mat": mat, "active": false, "age": 0.0, "life": 0.25, "world_pos": Vector2.ZERO}
	_sprite_pool.append(entry)
	return entry


func get_active_ghost_count() -> int:
	var cnt: int = _skin_ghosts.size()
	for s in _sprite_pool:
		if bool(s["active"]):
			cnt += 1
	return cnt


func clear_ghosts() -> void:
	_skin_ghosts.clear()
	for s in _sprite_pool:
		s["active"] = false
		var sp: Sprite2D = s["sprite"] as Sprite2D
		if is_instance_valid(sp):
			sp.visible = false
	queue_redraw()


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001:
		return

	var should_emit: bool = emitting or (Engine.is_editor_hint() and editor_preview)
	if should_emit:
		_emit_timer += dt
		var cur_pos: Vector2 = _get_tracked_world_pos()
		var dist_ok: bool = (not is_finite(_last_spawn_world.x)) or (cur_pos.distance_to(_last_spawn_world) >= min_distance_px) or (Engine.is_editor_hint() and editor_preview)
		if _emit_timer >= maxf(0.01, emit_interval_sec) and dist_ok:
			_emit_timer = 0.0
			spawn_ghost()

	# Обновляем призраки PFPixelSkin2D
	if not _skin_ghosts.is_empty():
		var alive: Array[Dictionary] = []
		for g in _skin_ghosts:
			var a: float = float(g["age"]) + dt
			if a < float(g["life"]):
				g["age"] = a
				alive.append(g)
		_skin_ghosts = alive
		queue_redraw()

	# Обновляем спрайтовые призраки
	for s in _sprite_pool:
		if not bool(s["active"]):
			continue
		var a: float = float(s["age"]) + dt
		var l: float = maxf(0.05, float(s["life"]))
		var sp: Sprite2D = s["sprite"] as Sprite2D
		if a >= l or not is_instance_valid(sp):
			s["active"] = false
			if is_instance_valid(sp):
				sp.visible = false
			continue
		s["age"] = a
		var u: float = clampf(a / l, 0.0, 1.0)
		var mat: ShaderMaterial = s["mat"] as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("age_norm", u)
			mat.set_shader_parameter("pixel_step_px", roundf(lerpf(pixelate_start_px, pixelate_end_px, u)))
			mat.set_shader_parameter("dissolve_strength", dissolve_strength)
			mat.set_shader_parameter("opacity", base_opacity)
			mat.set_shader_parameter("color_start", color_start)
			mat.set_shader_parameter("color_mid", color_mid)
			mat.set_shader_parameter("color_end", color_end)


func _get_tracked_world_pos() -> Vector2:
	if _target_skin != null and is_instance_valid(_target_skin):
		return _target_skin.global_position
	if _target_sprite != null and is_instance_valid(_target_sprite):
		return _target_sprite.global_position
	if _target_anim_sprite != null and is_instance_valid(_target_anim_sprite):
		return _target_anim_sprite.global_position
	return global_position


func _sample_color(u: float) -> Color:
	var c: Color
	if u < 0.45:
		c = color_start.lerp(color_mid, u / 0.45)
	else:
		c = color_mid.lerp(color_end, (u - 0.45) / 0.55)
	c.a = clampf((1.0 - u * 0.85) * base_opacity, 0.0, 1.0)
	return c


func _draw() -> void:
	if _skin_ghosts.is_empty():
		return
	for g in _skin_ghosts:
		var u: float = clampf(float(g["age"]) / maxf(0.05, float(g["life"])), 0.0, 1.0)
		var col: Color = _sample_color(u)
		var hi_col: Color = col.lightened(0.28)
		hi_col.a = col.a * 0.92
		var pix_step: float = maxf(1.0, roundf(lerpf(pixelate_start_px, pixelate_end_px, u)))
		var seed_v: float = float(g["seed"])
		_draw_skin_ghost_silhouette(g, u, pix_step, col, hi_col, seed_v)


func _q_pt(world_p: Vector2, step_px: float) -> Vector2:
	var lp: Vector2 = to_local(world_p)
	return PFGrid.snap_vec2(lp, step_px)


func _draw_skin_ghost_silhouette(g: Dictionary, u: float, step_px: float, col: Color, hi_col: Color, seed_v: float) -> void:
	var pel: Vector2 = _q_pt(g["pelvis"] as Vector2, step_px)
	var neck: Vector2 = _q_pt(g["neck"] as Vector2, step_px)
	var head_c: Vector2 = _q_pt(g["head_center"] as Vector2, step_px)
	var hsz: Vector2 = g["head_size"] as Vector2
	var thigh_r: float = float(g.get("thigh_r", 2.0))
	var arm_r: float = float(g.get("arm_r", 1.5))

	# При высоком растворении хвоста разбиваем силуэт на пиксельные блоки-фрагменты (Bayer/hash распад)
	if u > 0.52 and dissolve_strength > 0.25:
		var dissolve_p: float = clampf(((u - 0.52) / 0.48) * dissolve_strength, 0.0, 1.0)
		var anchors: Array[Vector2] = [
			head_c,
			neck,
			pel,
			_q_pt(g["knee_n"] as Vector2, step_px),
			_q_pt(g["ankle_n"] as Vector2, step_px),
			_q_pt(g["knee_f"] as Vector2, step_px),
			_q_pt(g["ankle_f"] as Vector2, step_px),
			_q_pt(g["hand_n"] as Vector2, step_px),
			_q_pt(g["item_tip"] as Vector2, step_px),
		]
		var coat_w: PackedVector2Array = g["coat_world"] as PackedVector2Array
		for cp in coat_w:
			anchors.append(_q_pt(cp, step_px))
		var blk: float = maxf(2.0, step_px)
		for idx in anchors.size():
			var h: float = absf(fmod(sin(seed_v * 17.1 + float(idx) * 31.7) * 43758.5453, 1.0))
			if h < dissolve_p * 0.85:
				continue
			var ap: Vector2 = anchors[idx]
			draw_rect(Rect2(ap - Vector2(blk * 0.5, blk * 0.5), Vector2(blk, blk)), col)
		return

	# Плащ (если есть)
	var coat: PackedVector2Array = g["coat_world"] as PackedVector2Array
	if coat.size() >= 4:
		var c0: Vector2 = _q_pt(coat[0], step_px)
		var c1: Vector2 = _q_pt(coat[1], step_px)
		var c2: Vector2 = _q_pt(coat[2], step_px)
		var c3: Vector2 = _q_pt(coat[3], step_px)
		draw_line(c0, c1, col, maxf(3.0, step_px * 2.0))
		draw_line(c1, c2, col, maxf(4.0, step_px * 2.2))
		draw_line(c2, c3, Color(col.r, col.g, col.b, col.a * 0.72), maxf(4.0, step_px * 2.4))

	# Дальние конечности
	var back_c := Color(col.r, col.g, col.b, col.a * 0.68)
	draw_line(_q_pt(g["hip_f"] as Vector2, step_px), _q_pt(g["knee_f"] as Vector2, step_px), back_c, maxf(2.0, thigh_r * 1.4))
	draw_line(_q_pt(g["knee_f"] as Vector2, step_px), _q_pt(g["ankle_f"] as Vector2, step_px), back_c, maxf(1.5, thigh_r * 1.1))
	draw_line(_q_pt(g["shoulder_f"] as Vector2, step_px), _q_pt(g["elbow_f"] as Vector2, step_px), back_c, maxf(1.5, arm_r * 1.3))
	draw_line(_q_pt(g["elbow_f"] as Vector2, step_px), _q_pt(g["hand_f"] as Vector2, step_px), back_c, maxf(1.5, arm_r * 1.1))

	# Торс и аккуратный скруглённый пиксельный силуэт головы (без «квадратной коробки»)
	var torso_w: float = (float(g.get("torso_half_top", 4.0)) + float(g.get("torso_half_bot", 4.0))) * 0.92
	draw_line(pel, neck, col, maxf(4.0, torso_w))
	var head_p: Vector2 = PFGrid.snap_vec2(neck + Vector2(0.0, -4.0), step_px)
	var hw: float = maxf(4.0, PFGrid.snap_float(hsz.x * 0.56, step_px))
	var hh: float = maxf(4.0, PFGrid.snap_float(hsz.y * 0.54, step_px))
	draw_rect(Rect2(head_p - Vector2(hw * 0.5, hh * 0.5), Vector2(hw, hh)), hi_col)
	draw_rect(Rect2(head_p - Vector2(hw * 0.5 - 1.0, hh * 0.5 + 1.0), Vector2(maxf(2.0, hw - 2.0), 1.0)), hi_col)
	# Задний пучок/капюшон по направлению взгляда
	var back_dir: float = 1.0 if bool(g.get("facing_left", false)) else -1.0
	draw_rect(Rect2(PFGrid.snap_vec2(head_p + Vector2(back_dir * (hw * 0.5), -1.0), step_px), Vector2(2.0, 2.0)), col)

	# Ближние конечности и оружие
	draw_line(_q_pt(g["hip_n"] as Vector2, step_px), _q_pt(g["knee_n"] as Vector2, step_px), col, maxf(2.0, thigh_r * 1.5))
	draw_line(_q_pt(g["knee_n"] as Vector2, step_px), _q_pt(g["ankle_n"] as Vector2, step_px), col, maxf(1.5, thigh_r * 1.2))
	draw_line(_q_pt(g["shoulder_n"] as Vector2, step_px), _q_pt(g["elbow_n"] as Vector2, step_px), hi_col, maxf(1.5, arm_r * 1.4))
	draw_line(_q_pt(g["elbow_n"] as Vector2, step_px), _q_pt(g["hand_n"] as Vector2, step_px), hi_col, maxf(1.5, arm_r * 1.2))
	draw_line(_q_pt(g["item_root"] as Vector2, step_px), _q_pt(g["item_tip"] as Vector2, step_px), hi_col, 1.5)
