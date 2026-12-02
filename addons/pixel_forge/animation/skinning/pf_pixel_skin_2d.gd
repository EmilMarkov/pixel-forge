@tool
class_name PFPixelSkin2D
extends Node2D
## Боевой гибридный рендерер Pixel Skinning System (Pixel Forge v3 — Модуль 2.0):
## Поддерживает 4 совместимых режима отображения:
## 1) PROCEDURAL_GEOMETRY — конические капсулы, сапоги, плащ, 3-ракурсные головы, оружие и дуга смаза;
## 2) SPRITE_PARTS        — привязка художественных текстур (PFSkinPartConfig) к частям тела с pivot и сокетами;
## 3) ANGLE_ATLAS         — выбор заранее нарисованных спрайтов по углу кости с гистерезисом (ноль искажения поворотом!);
## 4) FULL_FRAME_OVERRIDE — подмена цельным художественным кадром (из PFPixelPose.override_frame_tex или профиля);
## + Temporal Pixel Stability (гистерезис ракурсов, угловое квантование, единый SubViewport без GPU->CPU readback!),
## + Нулевой readback Onion Skin по кешу суставов + Animation LOD.

const SKIN_SHADER := "res://addons/pixel_forge/shaders/pf_pixel_skin.gdshader"

enum SkinRenderMode {
	PROCEDURAL_GEOMETRY,
	SPRITE_PARTS,
	ANGLE_ATLAS,
	FULL_FRAME_OVERRIDE,
}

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
@export var render_mode: SkinRenderMode = SkinRenderMode.PROCEDURAL_GEOMETRY:
	set(v):
		render_mode = v
		_ensure_demo_parts_if_needed()
		_sync_canvas_bounds()
		if _canvas != null:
			_canvas.queue_redraw()

@export_group("Temporal Pixel Stability & LOD")
@export var temporal_stability_enabled: bool = true
@export_range(0.0, 20.0, 1.0) var head_hysteresis_deg: float = 7.5
@export_range(0.0, 15.0, 1.0) var part_angle_quantize_deg: float = 5.0
@export var manual_pipeline_mode: bool = false
## 0 = обновлять каждый кадр; 1..4 = пропуск кадров рендера SubViewport для дальних персонажей (LOD)
@export_range(0, 4, 1) var lod_frame_skip: int = 0

@export_group("Pixel Outline & Relight")
@export var outline_enabled: bool = true:
	set(v):
		outline_enabled = v
		_sync_shader()

@export_range(0.0, 1.0, 0.05) var selout_lit_mix: float = 0.46:
	set(v):
		selout_lit_mix = v
		_sync_shader()

@export_range(0.0, 0.6, 0.02) var relight_key_amt: float = 0.24:
	set(v):
		relight_key_amt = v
		_sync_shader()

@export_range(0.0, 0.5, 0.02) var relight_front_amt: float = 0.12:
	set(v):
		relight_front_amt = v
		_sync_shader()

@export_range(0.0, 0.7, 0.02) var relight_rim_amt: float = 0.30:
	set(v):
		relight_rim_amt = v
		_sync_shader()

@export_range(0.0, 0.5, 0.02) var relight_shade_amt: float = 0.18:
	set(v):
		relight_shade_amt = v
		_sync_shader()

@export var onion_skin_enabled: bool = false:
	set(v):
		onion_skin_enabled = v
		if _onion_canvas != null:
			_onion_canvas.visible = v
			_onion_canvas.queue_redraw()

var _skeleton: PFPixelSkeleton2D = null
var _viewport: SubViewport = null
var _canvas: _PFSkinCanvas = null
var _out_sprite: Sprite2D = null
var _mat: ShaderMaterial = null
var _onion_canvas: _PFOnionCanvas = null
var _head_cache: Dictionary = {}
var _atlas_prev_idx: Dictionary = {}  # slot_name -> int (гистерезис углового атласа!)
var _last_head_key: String = "fwd"
var _stable_head_origin: Vector2 = Vector2.ZERO
var _has_stable_head: bool = false
var _demo_torso_cfg: PFSkinPartConfig = null
var _demo_weapon_atlas: PFSkinPartConfig = null
var _demo_boot_near_atlas: PFSkinPartConfig = null
var _demo_boot_far_atlas: PFSkinPartConfig = null
var _demo_full_frame: ImageTexture = null
var _live_override_tex: Texture2D = null
var _live_override_origin: Vector2 = Vector2.ZERO
var _eff_canvas_size: Vector2i = Vector2i(56, 64)
var _eff_origin_px: Vector2 = Vector2(28.0, 56.0)

# Честные диагностические счётчики (для профилирования и тестов Angle Atlas!)
var diag_selected_atlas_indices: Dictionary = {}
var diag_atlas_switch_count: int = 0
var diag_redraw_count: int = 0
var diag_skipped_lod_frames: int = 0

var _flash_amount: float = 0.0
var _flash_color: Color = Color("#fff5db")
var _telegraph_amount: float = 0.0
var _telegraph_color: Color = Color("#f23c38")
var _ghost_amount: float = 0.0
var _ghost_color: Color = Color(0.42, 0.84, 0.78, 0.58)
var _dissolve_amount: float = 0.0
var _dissolve_edge_color: Color = Color("#7cf0e4")
var _dissolve_edge_width: float = 0.14
var _dissolve_direction: Vector2 = Vector2(0.0, -1.0)
var _dissolve_cell_px: float = 1.0

# Кеш истории суставов для Onion Skin БЕЗ GPU->CPU get_image() readback!
var _onion_history: Array[Dictionary] = []
var _frame_tick: int = 0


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


func set_dissolve(
	amount: float,
	edge_color: Color = Color("#7cf0e4"),
	edge_width: float = 0.14,
	direction: Vector2 = Vector2(0.0, -1.0),
	cell_px: float = 1.0
) -> void:
	_dissolve_amount = clampf(amount, 0.0, 1.0)
	_dissolve_edge_color = edge_color
	_dissolve_edge_width = clampf(edge_width, 0.0, 0.35)
	_dissolve_direction = direction
	_dissolve_cell_px = clampf(cell_px, 1.0, 4.0)
	if _mat != null:
		_mat.set_shader_parameter("dissolve_amount", _dissolve_amount)
		_mat.set_shader_parameter("dissolve_edge_color", _dissolve_edge_color)
		_mat.set_shader_parameter("dissolve_edge_width", _dissolve_edge_width)
		_mat.set_shader_parameter("dissolve_direction", _dissolve_direction)
		_mat.set_shader_parameter("dissolve_cell_px", _dissolve_cell_px)


func get_dissolve() -> float:
	return _dissolve_amount


## Подмена кадра цельным художественным пиксель-арт спрайтом (сохраняет освещение, телеграф, вспышки и растворение!).
func set_override_frame(tex: Texture2D, origin_px: Vector2 = Vector2(-1.0, -1.0)) -> void:
	_live_override_tex = tex
	if tex != null:
		var fsz: Vector2 = tex.get_size()
		_live_override_origin = origin_px if origin_px.x >= 0.0 else Vector2(fsz.x * 0.5, fsz.y)
	else:
		_live_override_origin = Vector2.ZERO
	_sync_canvas_bounds()
	if _canvas != null:
		_canvas.queue_redraw()


func clear_override_frame() -> void:
	_live_override_tex = null
	_live_override_origin = Vector2.ZERO
	_sync_canvas_bounds()
	if _canvas != null:
		_canvas.queue_redraw()


func get_active_override_frame_texture() -> Texture2D:
	if _live_override_tex != null and render_mode == SkinRenderMode.FULL_FRAME_OVERRIDE:
		return _live_override_tex
	var sk: PFPixelSkeleton2D = get_skeleton()
	if sk != null and sk.current_pose != null and sk.current_pose.override_frame_tex != null:
		return sk.current_pose.override_frame_tex
	return null


func get_active_override_frame_origin() -> Vector2:
	if _live_override_tex != null and render_mode == SkinRenderMode.FULL_FRAME_OVERRIDE:
		return _live_override_origin
	var t: Texture2D = get_active_override_frame_texture()
	if t != null:
		var fsz: Vector2 = t.get_size()
		return Vector2(fsz.x * 0.5, fsz.y)
	return Vector2.ZERO


func _sync_canvas_bounds() -> void:
	if profile == null:
		return
	var target_sz: Vector2i = profile.canvas_size
	var target_orig: Vector2 = profile.origin_px
	if _live_override_tex != null and render_mode == SkinRenderMode.FULL_FRAME_OVERRIDE:
		var fsz: Vector2 = _live_override_tex.get_size()
		var half_w: float = maxf(_live_override_origin.x, fsz.x - _live_override_origin.x)
		var sym_w: int = maxi(profile.canvas_size.x, int(ceilf(half_w)) * 2 + 4)
		var sym_h: int = maxi(profile.canvas_size.y, int(ceilf(fsz.y)) + 6)
		target_sz = Vector2i(sym_w, sym_h)
		target_orig = Vector2(float(sym_w) * 0.5, maxf(profile.origin_px.y, _live_override_origin.y + 2.0))
	_eff_canvas_size = target_sz
	_eff_origin_px = target_orig
	if _viewport != null and _viewport.size != target_sz:
		_viewport.size = target_sz
	if _out_sprite != null:
		_out_sprite.offset = -target_orig


## Лёгкий снимок силуэта скелета в мировых координатах БЕЗ GPU->CPU readback (для PFAfterimageEmitter2D).
func get_silhouette_snapshot() -> Dictionary:
	var sk: PFPixelSkeleton2D = get_skeleton()
	if sk == null or profile == null or sk.joints.is_empty():
		return {}
	var j: Dictionary = sk.joints
	var coat_world := PackedVector2Array()
	var coat_src: PackedVector2Array = j.get("coat_pts", PackedVector2Array()) as PackedVector2Array
	if coat_src.is_empty():
		coat_src = sk._coat_pts
	for cp in coat_src:
		coat_world.append(sk.canvas_to_world(cp))
	var head_sz := Vector2(10.0, 10.0)
	var head_center_c: Vector2 = (j["neck"] as Vector2) + Vector2(0.0, -head_sz.y * 0.48)
	return {
		"world_origin": global_position,
		"facing_left": sk.facing_left,
		"pelvis": sk.canvas_to_world(j["pelvis"] as Vector2),
		"neck": sk.canvas_to_world(j["neck"] as Vector2),
		"head_center": sk.canvas_to_world(head_center_c),
		"head_size": head_sz,
		"hip_n": sk.canvas_to_world(j["hip_n"] as Vector2),
		"knee_n": sk.canvas_to_world(j["knee_n"] as Vector2),
		"ankle_n": sk.canvas_to_world(j["ankle_n"] as Vector2),
		"hip_f": sk.canvas_to_world(j["hip_f"] as Vector2),
		"knee_f": sk.canvas_to_world(j["knee_f"] as Vector2),
		"ankle_f": sk.canvas_to_world(j["ankle_f"] as Vector2),
		"shoulder_n": sk.canvas_to_world(j["shoulder_n"] as Vector2),
		"elbow_n": sk.canvas_to_world(j["elbow_n"] as Vector2),
		"hand_n": sk.canvas_to_world(j["hand_n"] as Vector2),
		"shoulder_f": sk.canvas_to_world(j["shoulder_f"] as Vector2),
		"elbow_f": sk.canvas_to_world(j["elbow_f"] as Vector2),
		"hand_f": sk.canvas_to_world(j["hand_f"] as Vector2),
		"item_root": sk.canvas_to_world(j["item_root"] as Vector2),
		"item_tip": sk.canvas_to_world(j["item_tip"] as Vector2),
		"coat_world": coat_world,
		"torso_half_top": profile.torso_half_top,
		"torso_half_bot": profile.torso_half_bot,
		"thigh_r": profile.r_thigh,
		"arm_r": profile.r_upper_arm,
	}


## Привязка пользовательской спрайтовой части или Angle Atlas в слот профиля.
func bind_part_config(slot_name: String, cfg: PFSkinPartConfig) -> void:
	if profile == null or slot_name == "" or cfg == null:
		return
	profile.part_configs[slot_name] = cfg
	if _canvas != null:
		_canvas.queue_redraw()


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

	if _onion_canvas == null:
		_onion_canvas = _PFOnionCanvas.new()
		_onion_canvas.name = "_OnionGhost"
		_onion_canvas.owner_skin = self
		_onion_canvas.visible = onion_skin_enabled
		PFGrid.apply_nearest(_onion_canvas)
		var unsh := CanvasItemMaterial.new()
		unsh.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		_onion_canvas.material = unsh
		add_child(_onion_canvas)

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


func reset_diagnostics() -> void:
	diag_selected_atlas_indices.clear()
	diag_atlas_switch_count = 0
	diag_redraw_count = 0
	diag_skipped_lod_frames = 0


func _apply_profile() -> void:
	if profile == null:
		return
	_head_cache.clear()
	_atlas_prev_idx.clear()
	diag_selected_atlas_indices.clear()
	_demo_torso_cfg = null
	_demo_weapon_atlas = null
	_demo_boot_near_atlas = null
	_demo_boot_far_atlas = null
	_demo_full_frame = null
	_ensure_demo_parts_if_needed()
	if _skeleton != null:
		_skeleton.profile = profile
	_sync_canvas_bounds()
	_sync_shader()
	if _canvas != null:
		_canvas.queue_redraw()


func _ensure_demo_parts_if_needed() -> void:
	if profile == null:
		return
	if render_mode == SkinRenderMode.SPRITE_PARTS:
		if _demo_torso_cfg == null:
			_demo_torso_cfg = PFSkinPartConfig.build_demo_torso_part(profile)
		if _demo_weapon_atlas == null:
			_demo_weapon_atlas = PFSkinPartConfig.build_demo_weapon_atlas(profile)
		if _demo_boot_near_atlas == null:
			_demo_boot_near_atlas = PFSkinPartConfig.build_demo_boot_atlas(profile, false)
		if _demo_boot_far_atlas == null:
			_demo_boot_far_atlas = PFSkinPartConfig.build_demo_boot_atlas(profile, true)
	elif render_mode == SkinRenderMode.ANGLE_ATLAS:
		if _demo_weapon_atlas == null:
			_demo_weapon_atlas = PFSkinPartConfig.build_demo_weapon_atlas(profile)
		if _demo_boot_near_atlas == null:
			_demo_boot_near_atlas = PFSkinPartConfig.build_demo_boot_atlas(profile, false)
		if _demo_boot_far_atlas == null:
			_demo_boot_far_atlas = PFSkinPartConfig.build_demo_boot_atlas(profile, true)
	elif render_mode == SkinRenderMode.FULL_FRAME_OVERRIDE and _demo_full_frame == null and profile.full_frame_fallback_tex == null:
		_demo_full_frame = _build_demo_full_frame(profile)


func _sync_shader() -> void:
	if _mat == null or profile == null:
		return
	_mat.set_shader_parameter("outline_color", profile.outline_color)
	_mat.set_shader_parameter("outline_enabled", 1.0 if outline_enabled else 0.0)
	_mat.set_shader_parameter("selout_lit_mix", selout_lit_mix)
	_mat.set_shader_parameter("relight_key_amt", relight_key_amt)
	_mat.set_shader_parameter("relight_front_amt", relight_front_amt)
	_mat.set_shader_parameter("relight_rim_amt", relight_rim_amt)
	_mat.set_shader_parameter("relight_shade_amt", relight_shade_amt)
	_mat.set_shader_parameter("flash_amount", _flash_amount)
	_mat.set_shader_parameter("flash_color", _flash_color)
	_mat.set_shader_parameter("telegraph_amount", _telegraph_amount)
	_mat.set_shader_parameter("telegraph_color", _telegraph_color)
	_mat.set_shader_parameter("ghost_amount", _ghost_amount)
	_mat.set_shader_parameter("ghost_color", _ghost_color)
	_mat.set_shader_parameter("dissolve_amount", _dissolve_amount)
	_mat.set_shader_parameter("dissolve_edge_color", _dissolve_edge_color)
	_mat.set_shader_parameter("dissolve_edge_width", _dissolve_edge_width)
	_mat.set_shader_parameter("dissolve_direction", _dissolve_direction)
	_mat.set_shader_parameter("dissolve_cell_px", _dissolve_cell_px)


func _process(_delta: float) -> void:
	if manual_pipeline_mode:
		return
	sync_and_redraw()


## ЭТАП 14 КОНВЕЙЕРА: синхронизирует отражение, LOD, историю Onion Skin и запускает перерисовку SubViewport.
func sync_and_redraw() -> void:
	var sk: PFPixelSkeleton2D = get_skeleton()
	if sk == null or _canvas == null or _out_sprite == null:
		return
	_out_sprite.flip_h = sk.facing_left
	if _mat != null:
		_mat.set_shader_parameter("facing_sign", -1.0 if sk.facing_left else 1.0)

	_frame_tick += 1
	if lod_frame_skip > 0 and (_frame_tick % (lod_frame_skip + 1)) != 0:
		diag_skipped_lod_frames += 1
		if _viewport != null:
			_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	diag_redraw_count += 1
	_canvas.queue_redraw()

	# Лёгкий Onion Skin без чтения GPU->CPU текстуры!
	if onion_skin_enabled and _onion_canvas != null:
		if (_frame_tick % 4) == 0 and not sk.joints.is_empty():
			var snap: Dictionary = {
				"world": global_position,
				"facing_left": sk.facing_left,
				"pelvis": sk.joints["pelvis"],
				"neck": sk.joints["neck"],
				"sh_n": sk.joints["shoulder_n"],
				"el_n": sk.joints["elbow_n"],
				"ha_n": sk.joints["hand_n"],
				"hip_n": sk.joints["hip_n"],
				"kn_n": sk.joints["knee_n"],
				"an_n": sk.joints["ankle_n"],
				"hip_f": sk.joints["hip_f"],
				"kn_f": sk.joints["knee_f"],
				"an_f": sk.joints["ankle_f"],
				"tip": sk.joints["item_tip"],
				"root": sk.joints["item_root"],
			}
			_onion_history.push_front(snap)
			if _onion_history.size() > 3:
				_onion_history.pop_back()
		_onion_canvas.visible = true
		_onion_canvas.queue_redraw()
	elif _onion_canvas != null:
		_onion_canvas.visible = false
		if not _onion_history.is_empty():
			_onion_history.clear()


## Выбор ракурса головы (fwd / up / down) с широким гистерезисом Temporal Pixel Stability!
## Во время спокойного бега/ходьбы голова остаётся стабильно прямой ("fwd") без рывков.
func resolve_head_angle_key(rel_head_deg: float) -> String:
	var hys: float = head_hysteresis_deg if temporal_stability_enabled else 0.0
	var down_enter: float = 22.0
	var up_enter: float = -19.0
	if _last_head_key == "down":
		if rel_head_deg < down_enter - hys:
			_last_head_key = "up" if rel_head_deg < up_enter else "fwd"
	elif _last_head_key == "up":
		if rel_head_deg > up_enter + hys:
			_last_head_key = "down" if rel_head_deg > down_enter else "fwd"
	else:
		if rel_head_deg > down_enter:
			_last_head_key = "down"
		elif rel_head_deg < up_enter:
			_last_head_key = "up"
	return _last_head_key


func resolve_part_config(slot_name: String) -> PFSkinPartConfig:
	if render_mode == SkinRenderMode.PROCEDURAL_GEOMETRY or render_mode == SkinRenderMode.FULL_FRAME_OVERRIDE:
		return null
	if profile != null and profile.part_configs.has(slot_name):
		var cfg: PFSkinPartConfig = profile.part_configs[slot_name] as PFSkinPartConfig
		if cfg != null:
			if render_mode == SkinRenderMode.ANGLE_ATLAS and cfg.angle_entries.is_empty():
				return null
			return cfg
	if render_mode == SkinRenderMode.SPRITE_PARTS:
		if slot_name == "torso":
			return _demo_torso_cfg
		if slot_name == "weapon":
			return _demo_weapon_atlas
		if slot_name == "boot_near":
			return _demo_boot_near_atlas
		if slot_name == "boot_far":
			return _demo_boot_far_atlas
	elif render_mode == SkinRenderMode.ANGLE_ATLAS:
		if slot_name == "weapon":
			return _demo_weapon_atlas
		if slot_name == "boot_near":
			return _demo_boot_near_atlas
		if slot_name == "boot_far":
			return _demo_boot_far_atlas
	return null


func resolve_atlas_entry(slot_name: String, cfg: PFSkinPartConfig, bone_angle_deg: float, context_tag: String = "") -> Dictionary:
	if cfg == null or cfg.angle_entries.is_empty():
		return {}
	var prev_i: int = int(_atlas_prev_idx.get(slot_name, -1))
	var idx: int = cfg.select_angle_index(bone_angle_deg, prev_i if temporal_stability_enabled else -1, context_tag)
	if idx < 0:
		return {}
	if prev_i >= 0 and idx != prev_i:
		diag_atlas_switch_count += 1
	_atlas_prev_idx[slot_name] = idx
	diag_selected_atlas_indices[slot_name] = idx
	return cfg.angle_entries[idx] as Dictionary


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


static func _build_demo_full_frame(prof: PFRigProfile) -> ImageTexture:
	# Выразительный цельный художественный силуэт-поза «Резонансная стойка» (для демонстрации FULL_FRAME_OVERRIDE)
	var img := Image.create(36, 46, false, Image.FORMAT_RGBA8)
	# Плащ-силуэт
	for y in range(14, 41):
		var t: float = float(y - 14) / 27.0
		var x0: int = int(roundf(11.0 - t * 6.0))
		var x1: int = int(roundf(22.0 + t * 4.0))
		for x in range(maxi(1, x0), mini(35, x1)):
			var c: Color = prof.coat_light if x > 18 else (prof.coat_mid if x > 12 else prof.coat_dark)
			if x == x0 or x == x1 - 1:
				c = prof.trim_color
			img.set_pixel(x, y, c)
	# Голова + волосы
	for y in range(4, 14):
		for x in range(13, 22):
			img.set_pixel(x, y, prof.skin_mid if (x >= 18 and y >= 7) else prof.hair_mid)
	# Сапоги строго на y = 41..44
	for y in range(41, 45):
		for x in range(11, 16):
			img.set_pixel(x, y, prof.leather_dark)
		for x in range(20, 26):
			img.set_pixel(x, y, prof.leather_mid)
	# Сияющий камертон перед собой
	for y in range(10, 29):
		img.set_pixel(27, y, prof.metal_light)
		img.set_pixel(28, y, prof.metal_mid)
	for y in range(6, 13):
		img.set_pixel(25, y, prof.accent_color)
		img.set_pixel(30, y, prof.accent_color)
	return ImageTexture.create_from_image(img)


# ============================================================================== ONION SKIN БЕЗ GPU->CPU READBACK!
class _PFOnionCanvas extends Node2D:
	var owner_skin: PFPixelSkin2D = null

	func _draw() -> void:
		if owner_skin == null or owner_skin.profile == null or owner_skin._onion_history.is_empty():
			return
		var orig: Vector2 = owner_skin.profile.origin_px
		for idx in owner_skin._onion_history.size():
			var snap: Dictionary = owner_skin._onion_history[idx]
			var a: float = 0.42 - float(idx) * 0.12
			var col := Color(0.32, 0.88, 1.0, maxf(0.12, a))
			var w_off: Vector2 = (snap["world"] as Vector2) - owner_skin.global_position
			var flip_x: float = -1.0 if bool(snap["facing_left"]) else 1.0
			var to_l := func(cp: Vector2) -> Vector2:
				var rel: Vector2 = cp - orig
				rel.x *= flip_x
				return PFGrid.snap_vec2(w_off + rel)
			var pel: Vector2 = to_l.call(snap["pelvis"] as Vector2)
			var nk: Vector2 = to_l.call(snap["neck"] as Vector2)
			draw_line(pel, nk, col, 3.0)
			draw_circle(nk + Vector2(0.0, -4.0), 3.5, col)
			draw_line(to_l.call(snap["hip_n"] as Vector2), to_l.call(snap["kn_n"] as Vector2), col, 2.0)
			draw_line(to_l.call(snap["kn_n"] as Vector2), to_l.call(snap["an_n"] as Vector2), col, 2.0)
			draw_line(to_l.call(snap["hip_f"] as Vector2), to_l.call(snap["kn_f"] as Vector2), col, 2.0)
			draw_line(to_l.call(snap["kn_f"] as Vector2), to_l.call(snap["an_f"] as Vector2), col, 2.0)
			draw_line(to_l.call(snap["sh_n"] as Vector2), to_l.call(snap["el_n"] as Vector2), col, 2.0)
			draw_line(to_l.call(snap["el_n"] as Vector2), to_l.call(snap["ha_n"] as Vector2), col, 2.0)
			draw_line(to_l.call(snap["root"] as Vector2), to_l.call(snap["tip"] as Vector2), col, 1.5)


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

		# РЕЖИМ 4: FULL FRAME OVERRIDE (живой покадровый спрайт или цельный кадр из позы/профиля!)
		if owner_skin.render_mode == PFPixelSkin2D.SkinRenderMode.FULL_FRAME_OVERRIDE and owner_skin._live_override_tex != null:
			var dst_live: Vector2 = PFGrid.snap_vec2(owner_skin._eff_origin_px - owner_skin._live_override_origin)
			draw_texture(owner_skin._live_override_tex, dst_live)
			return
		var full_tex: Texture2D = p.override_frame_tex
		if full_tex == null and owner_skin.render_mode == PFPixelSkin2D.SkinRenderMode.FULL_FRAME_OVERRIDE:
			full_tex = prof.full_frame_fallback_tex if prof.full_frame_fallback_tex != null else owner_skin._demo_full_frame
		if full_tex != null:
			var fsz: Vector2 = full_tex.get_size()
			var dst_pos: Vector2 = PFGrid.snap_vec2(Vector2(owner_skin._eff_origin_px.x - fsz.x * 0.5, owner_skin._eff_origin_px.y - fsz.y - 1.0) + p.override_frame_offset)
			draw_texture(full_tex, dst_pos)
			return

		# Согласованный root-relative pixel snap для верхней части тела (устраняет 1px разрывы между сегментами!)
		var raw_up_pelvis: Vector2 = j["upper_pelvis"] as Vector2
		var snap_d: Vector2 = (PFGrid.snap_vec2(raw_up_pelvis) - raw_up_pelvis) if owner_skin.temporal_stability_enabled else Vector2.ZERO
		var up_pelvis: Vector2 = raw_up_pelvis + snap_d
		var neck: Vector2 = (j["neck"] as Vector2) + snap_d
		var fw: Vector2 = j["fw"] as Vector2
		var up: Vector2 = j["up"] as Vector2
		var sh_n: Vector2 = (j["shoulder_n"] as Vector2) + snap_d
		var el_n: Vector2 = (j["elbow_n"] as Vector2) + snap_d
		var ha_n: Vector2 = (j["hand_n"] as Vector2) + snap_d
		var sh_f: Vector2 = (j["shoulder_f"] as Vector2) + snap_d
		var el_f: Vector2 = (j["elbow_f"] as Vector2) + snap_d
		var ha_f: Vector2 = (j["hand_f"] as Vector2) + snap_d
		var hip_n: Vector2 = j["hip_n"] as Vector2
		var kn_n: Vector2 = j["knee_n"] as Vector2
		var an_n: Vector2 = j["ankle_n"] as Vector2
		var hip_f: Vector2 = j["hip_f"] as Vector2
		var kn_f: Vector2 = j["knee_f"] as Vector2
		var an_f: Vector2 = j["ankle_f"] as Vector2

		# 1. Дальняя рука
		_draw_limb_or_part("upper_arm_far", sh_f, el_f, prof.r_upper_arm, prof.r_forearm, prof.coat_far, prof.coat_dark)
		_draw_limb_or_part("forearm_far", el_f, ha_f, prof.r_forearm, prof.r_forearm * 0.9, prof.leather_dark, prof.leather_mid)
		if prof.has_bracelet and p.accent_glow > 0.05:
			var glow_col: Color = prof.accent_color.lightened(clampf(p.accent_glow * 0.28, 0.0, 0.5))
			draw_rect(Rect2(PFGrid.snap_vec2(ha_f) - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), glow_col)

		# 2. Предмет за телом
		if p.item_hand != 3 and not p.item_front:
			_draw_weapon(j, p, prof, snap_d)

		# 3. Дальняя нога + геометрически точный сапог Heel/Sole/Toe (или Motion-Aware Boot Atlas!)
		_draw_limb_or_part("thigh_far", hip_f, kn_f, prof.r_thigh, prof.r_shin, prof.cloth_dark, prof.cloth_mid)
		_draw_limb_or_part("shin_far", kn_f, an_f, prof.r_shin, prof.r_boot * 0.85, prof.leather_dark, prof.leather_mid)
		_draw_boot_resolved("boot_far", an_f, j.get("heel_f", an_f) as Vector2, j.get("toe_f", an_f) as Vector2, float(j["foot_deg_f"]), p.foot_pivot_far, p.contact_far, prof.leather_dark, prof.leather_mid)

		# 4. Развевающаяся задняя пола плаща
		if prof.has_coat_tail:
			_draw_coat_tail(sk.get_coat_points_canvas(), prof)

		# 5. Ближняя нога + геометрически точный сапог Heel/Sole/Toe (или Motion-Aware Boot Atlas!)
		_draw_limb_or_part("thigh_near", hip_n, kn_n, prof.r_thigh, prof.r_shin, prof.cloth_mid, prof.cloth_light)
		_draw_limb_or_part("shin_near", kn_n, an_n, prof.r_shin, prof.r_boot * 0.88, prof.leather_mid, prof.leather_light)
		_draw_boot_resolved("boot_near", an_n, j.get("heel_n", an_n) as Vector2, j.get("toe_n", an_n) as Vector2, float(j["foot_deg_n"]), p.foot_pivot_near, p.contact_near, prof.leather_mid, prof.leather_light)

		# 6. Торс (поддерживает Sprite Parts / Angle Atlas + joint cap или процедурный вощёный плащ!)
		var torso_cfg: PFSkinPartConfig = owner_skin.resolve_part_config("torso")
		if torso_cfg != null and (torso_cfg.texture != null or not torso_cfg.angle_entries.is_empty()):
			_draw_configured_part("torso", torso_cfg, up_pelvis, float(j["lean_deg"]))
		else:
			_draw_torso(up_pelvis, fw, up, prof)

		# 7. Голова (3-ракурсная с гистерезисом Temporal Stability или художественный Head Angle Atlas!)
		var rel_head: float = float(j["lean_deg"]) - float(j["head_deg"])
		var h_key: String = owner_skin.resolve_head_angle_key(rel_head)
		var head_cfg: PFSkinPartConfig = owner_skin.resolve_part_config("head")
		if head_cfg != null and (head_cfg.texture != null or not head_cfg.angle_entries.is_empty()):
			var stable_neck: Vector2 = neck
			if owner_skin.temporal_stability_enabled:
				if not owner_skin._has_stable_head:
					owner_skin._stable_head_origin = PFGrid.snap_vec2(neck)
					owner_skin._has_stable_head = true
				else:
					if absf(neck.x - owner_skin._stable_head_origin.x) > 0.65:
						owner_skin._stable_head_origin.x = roundf(neck.x)
					if absf(neck.y - owner_skin._stable_head_origin.y) > 0.65:
						owner_skin._stable_head_origin.y = roundf(neck.y)
				stable_neck = owner_skin._stable_head_origin
			var h_ctx: String = "blink" if (p.blink and h_key == "fwd") else h_key
			_draw_configured_part("head", head_cfg, stable_neck, rel_head, h_ctx)
		else:
			var h_tex: ImageTexture = owner_skin.get_head_texture(h_key, p.blink)
			var raw_head: Vector2 = neck - Vector2(6.0, 9.5)
			var head_origin: Vector2 = PFGrid.snap_vec2(raw_head)
			if owner_skin.temporal_stability_enabled:
				if not owner_skin._has_stable_head:
					owner_skin._stable_head_origin = head_origin
					owner_skin._has_stable_head = true
				else:
					if absf(raw_head.x - owner_skin._stable_head_origin.x) > 0.68:
						owner_skin._stable_head_origin.x = roundf(raw_head.x)
					if absf(raw_head.y - owner_skin._stable_head_origin.y) > 0.68:
						owner_skin._stable_head_origin.y = roundf(raw_head.y)
				head_origin = owner_skin._stable_head_origin
			draw_texture(h_tex, head_origin)
			if prof.head_style == 0:
				var hlag: Vector2 = j["hair_lag"] as Vector2
				var bun_p: Vector2 = PFGrid.snap_vec2(neck + Vector2(-5.5 - hlag.x * 0.6, -7.2 + hlag.y * 0.5))
				draw_circle(bun_p, 2.4, prof.hair_mid)
				draw_rect(Rect2(bun_p + Vector2(-1.0, -2.0), Vector2(2.0, 1.0)), prof.hair_light)

		# 8. Ближняя рука + разделитель + joint cap на плече + нефритовый браслет (в режиме Sprite Parts!)
		_draw_capsule(sh_n + Vector2(0.0, 0.8), el_n + Vector2(0.0, 0.8), prof.r_upper_arm + 0.35, prof.r_forearm + 0.35, prof.coat_far, prof.coat_far)
		_draw_limb_or_part("upper_arm_near", sh_n, el_n, prof.r_upper_arm, prof.r_forearm, prof.coat_mid, prof.coat_light)
		_draw_limb_or_part("forearm_near", el_n, ha_n, prof.r_forearm, prof.r_forearm * 0.92, prof.leather_mid, prof.leather_light)
		if prof.has_bracelet and p.accent_glow > 0.05:
			var wrist_n: Vector2 = el_n.lerp(ha_n, 0.72)
			var br_col: Color = prof.accent_color.lightened(clampf(p.accent_glow * 0.28, 0.0, 0.45))
			draw_rect(Rect2(PFGrid.snap_vec2(wrist_n) - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), br_col)
		if torso_cfg != null and torso_cfg.joint_cap_texture != null:
			draw_texture(torso_cfg.joint_cap_texture, PFGrid.snap_vec2(sh_n - torso_cfg.joint_cap_pivot))

		# 9. Предмет (поддерживает 8-ракурсный Angle Atlas / Sprite Parts / процедурное оружие!) и серп-смаз
		if p.item_hand != 3 and p.item_front:
			_draw_weapon(j, p, prof, snap_d)
			if p.smear_alpha > 0.08:
				_draw_smear_arc(j, p, prof)

	func _draw_limb_or_part(slot: String, a: Vector2, b: Vector2, r0: float, r1: float, base_col: Color, lit_col: Color) -> void:
		var cfg: PFSkinPartConfig = owner_skin.resolve_part_config(slot)
		if cfg != null and (cfg.texture != null or not cfg.angle_entries.is_empty()):
			var ang: float = rad_to_deg(atan2(b.x - a.x, b.y - a.y))
			_draw_configured_part(slot, cfg, a, ang)
			return
		_draw_capsule(a, b, r0, r1, base_col, lit_col)

	func _draw_configured_part(slot: String, cfg: PFSkinPartConfig, anchor: Vector2, bone_deg: float, context_tag: String = "") -> void:
		var tex: Texture2D = cfg.texture
		var piv: Vector2 = cfg.pivot
		var off: Vector2 = cfg.local_offset
		var use_rot: bool = cfg.rotate_with_bone
		var clamped_deg: float = clampf(bone_deg, cfg.min_angle_deg, cfg.max_angle_deg)

		# ANGLE ATLAS + Motion-Aware Context: выбираем заранее нарисованный спрайт с гистерезисом!
		if not cfg.angle_entries.is_empty():
			var ent: Dictionary = owner_skin.resolve_atlas_entry(slot, cfg, clamped_deg, context_tag)
			if not ent.is_empty():
				tex = ent.get("texture", tex) as Texture2D
				piv = ent.get("pivot", piv) as Vector2
				off += ent.get("offset", Vector2.ZERO) as Vector2
				use_rot = false

		if tex == null:
			return
		var pos: Vector2 = PFGrid.snap_vec2(anchor + off)
		if use_rot:
			var q_step: float = maxf(1.0, owner_skin.part_angle_quantize_deg) if owner_skin.temporal_stability_enabled else 0.1
			var q_deg: float = roundf(clamped_deg / q_step) * q_step
			draw_set_transform(pos, deg_to_rad(-q_deg), Vector2.ONE)
			draw_texture(tex, -piv)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			draw_texture(tex, PFGrid.snap_vec2(pos - piv))

	func _draw_boot_resolved(
		slot: String,
		ankle: Vector2,
		heel: Vector2,
		toe: Vector2,
		foot_deg: float,
		pivot_val: float,
		contact_val: float,
		dark_c: Color,
		mid_c: Color
	) -> void:
		var b_cfg: PFSkinPartConfig = owner_skin.resolve_part_config(slot)
		if b_cfg != null and (b_cfg.texture != null or not b_cfg.angle_entries.is_empty()):
			var ctx: String = "swing"
			if contact_val >= 0.40:
				if pivot_val <= -0.35:
					ctx = "heel"
				elif pivot_val >= 0.35:
					ctx = "toe"
				else:
					ctx = "flat"
			_draw_configured_part(slot, b_cfg, ankle, foot_deg, ctx)
			return
		_draw_boot_from_heel_toe(ankle, heel, toe, foot_deg, dark_c, mid_c)

	## Геометрически точная отрисовка сапога СТРОГО по решённой подошве heel -> toe!
	## Нижняя грань сапога лежит точно на отрезке heel..toe -> ноль проникновения в пол при Heel/Toe перекате!
	func _draw_boot_from_heel_toe(ankle: Vector2, heel: Vector2, toe: Vector2, foot_deg: float, dark_c: Color, mid_c: Color) -> void:
		var span: Vector2 = toe - heel
		if span.length_squared() < 1.0:
			_draw_boot(ankle, foot_deg, dark_c, mid_c)
			return
		var fdir: Vector2 = span.normalized()
		var up_f := Vector2(fdir.y, -fdir.x)
		if up_f.y > 0.0:
			up_f = -up_f
		var pts := PackedVector2Array([
			ankle - fdir * 1.7 + up_f * 0.4,
			ankle + fdir * 1.6 + up_f * 0.4,
			toe + up_f * 1.1,
			toe,
			heel,
		])
		draw_colored_polygon(pts, dark_c)
		var top_pts := PackedVector2Array([
			ankle - fdir * 1.1 + up_f * 0.3,
			ankle + fdir * 1.5 + up_f * 0.3,
			toe - fdir * 0.6 + up_f * 1.2,
			heel + fdir * 0.6 + up_f * 1.3,
		])
		draw_colored_polygon(top_pts, mid_c)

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
		var lit_side: float = 1.0 if (n.x * 0.55 - n.y) >= 0.0 else -1.0
		var lit_poly := PackedVector2Array([
			a + n * (r0 * lit_side),
			b + n * (r1 * lit_side),
			b + n * (r1 * 0.1 * lit_side),
			a + n * (r0 * 0.1 * lit_side),
		])
		draw_colored_polygon(lit_poly, lit_col)

	func _draw_boot(ankle: Vector2, foot_deg: float, dark_c: Color, mid_c: Color) -> void:
		var q_deg: float = roundf(foot_deg / 3.0) * 3.0 if owner_skin.temporal_stability_enabled else foot_deg
		var r: float = deg_to_rad(q_deg)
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

		var front_poly := PackedVector2Array([
			up_pelvis + fw * 0.2 - up * 2.0,
			up_pelvis + fw * (hb + 0.4) - up * 2.0,
			up_pelvis + fw * ht + up * top_y,
			up_pelvis + fw * 0.2 + up * top_y,
		])
		draw_colored_polygon(front_poly, prof.coat_light)

		if prof.has_capelet:
			var cape_poly := PackedVector2Array([
				up_pelvis - fw * (ht + 1.4) + up * (top_y - 4.2),
				up_pelvis + fw * (ht + 0.5) + up * (top_y - 3.6),
				up_pelvis + fw * (ht + 0.2) + up * top_y,
				up_pelvis - fw * (ht + 0.8) + up * top_y,
			])
			draw_colored_polygon(cape_poly, prof.coat_light)
			draw_line(cape_poly[0], cape_poly[1], prof.trim_color, 1.0)

		draw_line(
			up_pelvis + fw * (hb + 0.1) - up * 1.8,
			up_pelvis + fw * (ht - 0.2) + up * (top_y - 1.0),
			prof.trim_color,
			1.0
		)

		var belt_l: Vector2 = up_pelvis - fw * (hb + 0.6) + up * 1.2
		var belt_r: Vector2 = up_pelvis + fw * (hb + 0.6) + up * 1.2
		draw_line(belt_l, belt_r, prof.leather_dark, 2.2)
		var buckle: Vector2 = up_pelvis + fw * 1.4 + up * 1.2
		draw_rect(Rect2(PFGrid.snap_vec2(buckle) - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), prof.metal_light)
		var pouch: Vector2 = up_pelvis - fw * (hb + 1.2) - up * 0.8
		draw_rect(Rect2(PFGrid.snap_vec2(pouch) - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), prof.leather_mid)

	func _draw_weapon(j: Dictionary, p: PFPixelPose, prof: PFRigProfile, snap_d: Vector2 = Vector2.ZERO) -> void:
		var w_cfg: PFSkinPartConfig = owner_skin.resolve_part_config("weapon")
		if w_cfg != null and (w_cfg.texture != null or not w_cfg.angle_entries.is_empty()):
			_draw_configured_part("weapon", w_cfg, (j["item_anchor"] as Vector2) + snap_d, float(j["item_angle_deg"]))
			return

		var root_p: Vector2 = (j["item_root"] as Vector2) + snap_d
		var tip_p: Vector2 = (j["item_tip"] as Vector2) + snap_d
		var dir: Vector2 = (tip_p - root_p).normalized() if tip_p.distance_squared_to(root_p) > 0.1 else Vector2.DOWN
		var perp := Vector2(-dir.y, dir.x)

		if prof.weapon_style == 0:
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
			var head_c: Vector2 = root_p.lerp(tip_p, 0.82)
			draw_line(root_p, head_c, prof.leather_mid, 2.0)
			draw_circle(head_c, 3.6, prof.metal_dark)
			draw_circle(head_c - Vector2(0.5, 0.6), 2.8, prof.metal_mid)
			draw_circle(head_c - Vector2(1.0, 1.0), 1.4, prof.metal_light)
		elif prof.weapon_style == 2:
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
