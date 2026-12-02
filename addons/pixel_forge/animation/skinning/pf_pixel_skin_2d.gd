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
const _BUILTIN_PART_SLOTS := {
	"head": true, "torso": true, "pelvis": true, "weapon": true,
	"boot_near": true, "boot_far": true,
	"upper_arm_near": true, "upper_arm_far": true, "forearm_near": true, "forearm_far": true,
	"hand_near": true, "hand_far": true, "thigh_near": true, "thigh_far": true,
	"shin_near": true, "shin_far": true,
}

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

# Честные диагностические счётчики (для профилирования, Angle Atlas и Visual Contacts!)
var diag_selected_atlas_indices: Dictionary = {}
var diag_atlas_switch_count: int = 0
var diag_redraw_count: int = 0
var diag_skipped_lod_frames: int = 0
var diag_draw_atlas_resolves: int = 0
var diag_near_visual_contact_error_px: float = 0.0
var diag_near_atlas_geometry_error_px: float = 0.0
var diag_far_visual_contact_error_px: float = 0.0
var diag_far_atlas_geometry_error_px: float = 0.0

# Предрендерный буфер финальной позы (Rendered Pose, Pixel Forge v4.2 — реиспользуется без лишних аллокаций!)
var _rendered_pose_pass_id: int = 0
var _rendered_pose_valid: bool = false
var _rp_parts: Dictionary = {}
var _rp_selected_textures: Dictionary = {}
var _rp_visual_joints_canvas: Dictionary = {}
var _rp_visual_sockets_canvas: Dictionary = {}
var _rp_visual_contacts_canvas: Dictionary = {}
var _rp_socket_validity: Dictionary = {}
var _rp_boot_metrics: Dictionary = {}
var _rp_override_active: bool = false
var _rp_override_tex: Texture2D = null
var _rp_override_dst: Vector2 = Vector2.ZERO
var _rp_override_origin: Vector2 = Vector2.ZERO
var _rp_snap_delta: Vector2 = Vector2.ZERO
var _rp_head_key: String = "fwd"
var _rp_head_draw_pos: Vector2 = Vector2.ZERO
var _rp_head_tex_fallback: ImageTexture = null
var _rp_weapon_tip_canvas: Vector2 = Vector2.ZERO
var _rp_weapon_angle_deg: float = 0.0
var _rp_facing_left: bool = false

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
	diag_draw_atlas_resolves = 0
	diag_near_visual_contact_error_px = 0.0
	diag_near_atlas_geometry_error_px = 0.0
	diag_far_visual_contact_error_px = 0.0
	diag_far_atlas_geometry_error_px = 0.0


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
## Если prepare_rendered_pose() ещё не вызывался (автономный режим без контроллера), подготавливает Rendered Pose.
func sync_and_redraw(already_prepared: bool = false) -> void:
	var sk: PFPixelSkeleton2D = get_skeleton()
	if sk == null or _canvas == null or _out_sprite == null:
		return
	if not already_prepared:
		prepare_rendered_pose(sk, null)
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
	var pair: Dictionary = _resolve_atlas_entry_with_index(slot_name, cfg, bone_angle_deg, context_tag)
	return pair.get("entry", {}) as Dictionary


func _resolve_atlas_entry_with_index(slot_name: String, cfg: PFSkinPartConfig, bone_angle_deg: float, context_tag: String = "") -> Dictionary:
	if cfg == null or cfg.angle_entries.is_empty():
		return {"index": -1, "entry": {}}
	var prev_i: int = int(_atlas_prev_idx.get(slot_name, -1))
	var idx: int = cfg.select_angle_index(bone_angle_deg, prev_i if temporal_stability_enabled else -1, context_tag)
	if idx < 0:
		return {"index": -1, "entry": {}}
	if prev_i >= 0 and idx != prev_i:
		diag_atlas_switch_count += 1
	_atlas_prev_idx[slot_name] = idx
	diag_selected_atlas_indices[slot_name] = idx
	return {"index": idx, "entry": cfg.angle_entries[idx] as Dictionary}


# ============================================================================== ПРЕДРЕНДЕРНЫЙ БУФЕР RENDERED POSE & VISUAL SOCKETS (v4.2)
## Вычисляет выбор всех художественных кадров, Angle Atlas, квантизацию, визуальные трансформации,
## визуальные сокеты и контактные метрики ДО отправки событий и ДО _draw()!
func prepare_rendered_pose(sk: PFPixelSkeleton2D = null, active_sprite_frame: PFSpriteFrameMeta = null) -> void:
	if sk == null:
		sk = get_skeleton()
	if sk == null or profile == null:
		_rendered_pose_valid = false
		return

	_rendered_pose_pass_id += 1
	_rp_parts.clear()
	_rp_selected_textures.clear()
	_rp_visual_joints_canvas.clear()
	_rp_visual_sockets_canvas.clear()
	_rp_visual_contacts_canvas.clear()
	_rp_socket_validity.clear()
	_rp_boot_metrics.clear()
	_rp_override_active = false
	_rp_override_tex = null
	_rp_override_dst = Vector2.ZERO
	_rp_override_origin = _eff_origin_px
	_rp_snap_delta = Vector2.ZERO
	_rp_facing_left = sk.facing_left
	diag_near_visual_contact_error_px = 0.0
	diag_near_atlas_geometry_error_px = 0.0
	diag_far_visual_contact_error_px = 0.0
	diag_far_atlas_geometry_error_px = 0.0

	var p: PFPixelPose = sk.current_pose if sk.current_pose != null else PFPixelPose.new()
	var j: Dictionary = sk.joints

	# 1. РЕЖИМ FULL_FRAME_OVERRIDE (цельный художественный кадр + метаданные PFSpriteFrameMeta)
	if render_mode == SkinRenderMode.FULL_FRAME_OVERRIDE and _live_override_tex != null:
		_rp_override_active = true
		_rp_override_tex = _live_override_tex
		_rp_override_origin = _live_override_origin
		_rp_override_dst = PFGrid.snap_vec2(_eff_origin_px - _live_override_origin)
		_rp_selected_textures["full_frame"] = _live_override_tex
		_populate_override_visual_metadata(active_sprite_frame, _rp_override_dst, _live_override_origin)
		_rendered_pose_valid = true
		return

	var full_tex: Texture2D = p.override_frame_tex
	if full_tex == null and render_mode == SkinRenderMode.FULL_FRAME_OVERRIDE:
		full_tex = profile.full_frame_fallback_tex if profile.full_frame_fallback_tex != null else _demo_full_frame
	if full_tex != null:
		var fsz: Vector2 = full_tex.get_size()
		_rp_override_active = true
		_rp_override_tex = full_tex
		_rp_override_origin = Vector2(fsz.x * 0.5, fsz.y)
		_rp_override_dst = PFGrid.snap_vec2(Vector2(_eff_origin_px.x - fsz.x * 0.5, _eff_origin_px.y - fsz.y - 1.0) + p.override_frame_offset)
		_rp_selected_textures["full_frame"] = full_tex
		_populate_override_visual_metadata(active_sprite_frame, _rp_override_dst, _rp_override_origin)
		_rendered_pose_valid = true
		return

	if j.is_empty():
		_rendered_pose_valid = false
		return

	# 2. Согласованный root-relative pixel snap для верхней части тела (единый для рендера и сокетов!)
	var raw_up_pelvis: Vector2 = j["upper_pelvis"] as Vector2
	var snap_d: Vector2 = (PFGrid.snap_vec2(raw_up_pelvis) - raw_up_pelvis) if temporal_stability_enabled else Vector2.ZERO
	_rp_snap_delta = snap_d

	var up_pelvis: Vector2 = raw_up_pelvis + snap_d
	var pelvis_c: Vector2 = (j["pelvis"] as Vector2) + snap_d
	var neck: Vector2 = (j["neck"] as Vector2) + snap_d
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
	var is_proc_mode: bool = (render_mode == SkinRenderMode.PROCEDURAL_GEOMETRY)

	# Заполняем базовые визуальные суставы in-place (без 16 лишних Dictionary-аллокаций каждый кадр!)
	_rp_visual_joints_canvas["pelvis"] = PFGrid.snap_vec2(pelvis_c)
	_rp_visual_joints_canvas["upper_pelvis"] = PFGrid.snap_vec2(up_pelvis)
	_rp_visual_joints_canvas["neck"] = PFGrid.snap_vec2(neck)
	_rp_visual_joints_canvas["head"] = PFGrid.snap_vec2(neck + Vector2(0.0, -5.0))
	_rp_visual_joints_canvas["shoulder_n"] = PFGrid.snap_vec2(sh_n)
	_rp_visual_joints_canvas["elbow_n"] = PFGrid.snap_vec2(el_n)
	_rp_visual_joints_canvas["hand_n"] = PFGrid.snap_vec2(ha_n)
	_rp_visual_joints_canvas["shoulder_f"] = PFGrid.snap_vec2(sh_f)
	_rp_visual_joints_canvas["elbow_f"] = PFGrid.snap_vec2(el_f)
	_rp_visual_joints_canvas["hand_f"] = PFGrid.snap_vec2(ha_f)
	_rp_visual_joints_canvas["hip_n"] = PFGrid.snap_vec2(hip_n)
	_rp_visual_joints_canvas["knee_n"] = PFGrid.snap_vec2(kn_n)
	_rp_visual_joints_canvas["ankle_n"] = PFGrid.snap_vec2(an_n)
	_rp_visual_joints_canvas["hip_f"] = PFGrid.snap_vec2(hip_f)
	_rp_visual_joints_canvas["knee_f"] = PFGrid.snap_vec2(kn_f)
	_rp_visual_joints_canvas["ankle_f"] = PFGrid.snap_vec2(an_f)

	# 3. Конечности (пропускаем полностью в PROCEDURAL_GEOMETRY!)
	if not is_proc_mode and not profile.part_configs.is_empty():
		_prepare_limb_slot("upper_arm_far", sh_f, el_f)
		_prepare_limb_slot("forearm_far", el_f, ha_f)
		_prepare_limb_slot("hand_far", ha_f, ha_f + (ha_f - el_f).normalized() * 3.0)
		_prepare_limb_slot("thigh_far", hip_f, kn_f)
		_prepare_limb_slot("shin_far", kn_f, an_f)
		_prepare_limb_slot("thigh_near", hip_n, kn_n)
		_prepare_limb_slot("shin_near", kn_n, an_n)
		_prepare_limb_slot("upper_arm_near", sh_n, el_n)
		_prepare_limb_slot("forearm_near", el_n, ha_n)
		_prepare_limb_slot("hand_near", ha_n, ha_n + (ha_n - el_n).normalized() * 3.0)

	# 4. Таз и торс
	var lean_deg: float = float(j["lean_deg"])
	if not is_proc_mode:
		if profile.part_configs.has("pelvis"):
			_prepare_configured_slot("pelvis", pelvis_c, lean_deg * 0.45, "")
		var torso_rec: Dictionary = _prepare_configured_slot("torso", up_pelvis, lean_deg, "")
		if not torso_rec.is_empty():
			var torso_cfg: PFSkinPartConfig = torso_rec["cfg"] as PFSkinPartConfig
			if torso_cfg != null and torso_cfg.joint_cap_texture != null:
				torso_rec["joint_cap_tex"] = torso_cfg.joint_cap_texture
				torso_rec["joint_cap_pos"] = PFGrid.snap_vec2(sh_n - torso_cfg.joint_cap_pivot)

	# 5. Голова (с гистерезисом Temporal Pixel Stability — больше НЕ мутируется внутри _draw!)
	var rel_head: float = lean_deg - float(j["head_deg"])
	var h_key: String = resolve_head_angle_key(rel_head)
	_rp_head_key = h_key
	var head_cfg: PFSkinPartConfig = resolve_part_config("head")
	if head_cfg != null and (head_cfg.texture != null or not head_cfg.angle_entries.is_empty()):
		var stable_neck: Vector2 = neck
		if temporal_stability_enabled:
			if not _has_stable_head:
				_stable_head_origin = PFGrid.snap_vec2(neck)
				_has_stable_head = true
			else:
				if absf(neck.x - _stable_head_origin.x) > 0.65:
					_stable_head_origin.x = roundf(neck.x)
				if absf(neck.y - _stable_head_origin.y) > 0.65:
					_stable_head_origin.y = roundf(neck.y)
			stable_neck = _stable_head_origin
		var h_ctx: String = "blink" if (p.blink and h_key == "fwd") else h_key
		_prepare_configured_slot("head", stable_neck, rel_head, h_ctx)
		_rp_visual_joints_canvas["head"] = PFGrid.snap_vec2(stable_neck + Vector2(0.0, -5.0))
	else:
		_rp_head_tex_fallback = get_head_texture(h_key, p.blink)
		_rp_selected_textures["head"] = _rp_head_tex_fallback
		var raw_head: Vector2 = neck - Vector2(6.0, 9.5)
		var head_origin: Vector2 = PFGrid.snap_vec2(raw_head)
		if temporal_stability_enabled:
			if not _has_stable_head:
				_stable_head_origin = head_origin
				_has_stable_head = true
			else:
				if absf(raw_head.x - _stable_head_origin.x) > 0.68:
					_stable_head_origin.x = roundf(raw_head.x)
				if absf(raw_head.y - _stable_head_origin.y) > 0.68:
					_stable_head_origin.y = roundf(raw_head.y)
			head_origin = _stable_head_origin
		_rp_head_draw_pos = head_origin
		_rp_visual_joints_canvas["head"] = head_origin + Vector2(5.5, 4.5)

	# 6. Сапоги (Motion-Aware Boot Atlas + раздельный расчёт Logical / Visual Contact / Atlas Geometry Error!)
	_prepare_boot_slot("boot_far", false, sk, p, an_f, j.get("heel_f", an_f) as Vector2, j.get("sole_f", an_f) as Vector2, j.get("toe_f", an_f) as Vector2, float(j["foot_deg_f"]), p.foot_pivot_far, p.contact_far)
	_prepare_boot_slot("boot_near", true, sk, p, an_n, j.get("heel_n", an_n) as Vector2, j.get("sole_n", an_n) as Vector2, j.get("toe_n", an_n) as Vector2, float(j["foot_deg_n"]), p.foot_pivot_near, p.contact_near)

	# 7. Оружие (8-ракурсный Angle Atlas -> точные визуальные сокеты item_root / item_tip / weapon_fx / grip / trail_start / trail_end!)
	var w_anchor: Vector2 = (j["item_anchor"] as Vector2) + snap_d
	var w_math_deg: float = float(j["item_angle_deg"])
	var w_rec: Dictionary = _prepare_configured_slot("weapon", w_anchor, w_math_deg, "")
	if not w_rec.is_empty():
		_rp_weapon_angle_deg = float(w_rec["atlas_angle_deg"]) if int(w_rec["atlas_idx"]) >= 0 else float(w_rec["quantized_deg"])
		if _rp_visual_sockets_canvas.has("item_tip"):
			_rp_weapon_tip_canvas = _rp_visual_sockets_canvas["item_tip"] as Vector2
		else:
			# У текстуры оружия отсутствуют метаданные сокетов — честный fallback с флагом exact_visual = false!
			var fallback_root: Vector2 = PFGrid.snap_vec2((j["item_root"] as Vector2) + snap_d)
			var fallback_tip: Vector2 = PFGrid.snap_vec2((j["item_tip"] as Vector2) + snap_d)
			_rp_weapon_tip_canvas = fallback_tip
			for pair in [["item_root", fallback_root], ["item_tip", fallback_tip], ["weapon_fx", fallback_tip], ["grip", PFGrid.snap_vec2(w_anchor)], ["trail_start", fallback_root.lerp(fallback_tip, 0.5)], ["trail_end", fallback_tip]]:
				var skey: String = String(pair[0])
				_rp_visual_sockets_canvas[skey] = pair[1]
				_rp_socket_validity[skey] = {
					"valid": true,
					"exact_visual": false,
					"source": "logical_fallback",
					"status": "missing",
					"slot": "weapon",
					"atlas_idx": int(w_rec["atlas_idx"]),
				}
	else:
		# Процедурное оружие: рисуется напрямую по item_root -> item_tip
		var proc_root: Vector2 = PFGrid.snap_vec2((j["item_root"] as Vector2) + snap_d)
		var proc_tip: Vector2 = PFGrid.snap_vec2((j["item_tip"] as Vector2) + snap_d)
		_rp_weapon_tip_canvas = proc_tip
		_rp_weapon_angle_deg = w_math_deg
		for pair in [["item_root", proc_root], ["item_tip", proc_tip], ["weapon_fx", proc_tip], ["grip", PFGrid.snap_vec2(w_anchor)], ["trail_start", proc_root.lerp(proc_tip, 0.56)], ["trail_end", proc_tip]]:
			var skey: String = String(pair[0])
			_rp_visual_sockets_canvas[skey] = pair[1]
			_rp_socket_validity[skey] = {
				"valid": true,
				"exact_visual": is_proc_mode,
				"source": "procedural_geometry" if is_proc_mode else "logical_fallback",
				"status": "procedural" if is_proc_mode else "missing",
				"slot": "weapon",
				"atlas_idx": -1,
			}

	# 8. Произвольные пользовательские части/сокеты из profile.part_configs (аксессуары, свет, интеракции)
	if not is_proc_mode and profile != null and not profile.part_configs.is_empty():
		for custom_slot in profile.part_configs.keys():
			var csn: String = String(custom_slot)
			if _BUILTIN_PART_SLOTS.has(csn):
				continue
			var ccfg: PFSkinPartConfig = resolve_part_config(csn)
			if ccfg == null:
				continue
			var anchor_j: String = String(ccfg.allowed_transforms.get("anchor_joint", "pelvis"))
			var anchor_pt: Vector2 = (_rp_visual_joints_canvas.get(anchor_j, pelvis_c) as Vector2)
			_prepare_configured_slot(csn, anchor_pt, lean_deg, "")

	_rendered_pose_valid = true


func _populate_override_visual_metadata(fm: PFSpriteFrameMeta, dst_tl: Vector2, orig_px: Vector2) -> void:
	if fm == null:
		return
	var base_origin: Vector2 = dst_tl + orig_px
	for jn in fm.joints.keys():
		var k: String = String(jn)
		var loc: Vector2 = fm.joints[jn] as Vector2
		var st: String = fm.get_annotation_status(k)
		_rp_visual_joints_canvas[k] = base_origin + loc
		_rp_socket_validity[k] = {
			"valid": true,
			"exact_visual": st == "verified",
			"source": "sprite_frame_meta",
			"status": st,
			"slot": "full_frame",
			"atlas_idx": fm.frame_index,
		}
		if k in ["heel_n", "sole_n", "toe_n", "ankle_n", "heel_f", "sole_f", "toe_f", "ankle_f"]:
			_rp_visual_contacts_canvas[k] = base_origin + loc
	if _rp_visual_contacts_canvas.has("sole_n"):
		_rp_visual_contacts_canvas["active_contact_n"] = _rp_visual_contacts_canvas["sole_n"]
	if _rp_visual_contacts_canvas.has("sole_f"):
		_rp_visual_contacts_canvas["active_contact_f"] = _rp_visual_contacts_canvas["sole_f"]
	for sn in fm.sockets.keys():
		var skey: String = String(sn)
		var sloc: Vector2 = fm.sockets[sn] as Vector2
		var sst: String = fm.get_annotation_status(skey)
		_rp_visual_sockets_canvas[skey] = base_origin + sloc
		_rp_socket_validity[skey] = {
			"valid": true,
			"exact_visual": sst == "verified",
			"source": "sprite_frame_meta",
			"status": sst,
			"slot": "full_frame",
			"atlas_idx": fm.frame_index,
		}
	for cn in fm.cloth_anchors.keys():
		var ckey: String = String(cn)
		var cloc: Vector2 = fm.cloth_anchors[cn] as Vector2
		var cst: String = fm.get_annotation_status(ckey)
		_rp_visual_sockets_canvas[ckey] = base_origin + cloc
		_rp_socket_validity[ckey] = {
			"valid": true,
			"exact_visual": cst == "verified",
			"source": "sprite_frame_meta",
			"status": cst,
			"slot": "full_frame",
			"atlas_idx": fm.frame_index,
		}


func _prepare_limb_slot(slot: String, a: Vector2, b: Vector2) -> Dictionary:
	var cfg: PFSkinPartConfig = resolve_part_config(slot)
	if cfg == null or (cfg.texture == null and cfg.angle_entries.is_empty()):
		return {}
	var ang: float = rad_to_deg(atan2(b.x - a.x, b.y - a.y))
	var rec: Dictionary = _prepare_configured_slot(slot, a, ang, "")
	if not rec.is_empty():
		if cfg.joint_cap_texture != null:
			rec["joint_cap_tex"] = cfg.joint_cap_texture
			rec["joint_cap_pos"] = PFGrid.snap_vec2(a - cfg.joint_cap_pivot)
		if cfg.joint_cap_end_texture != null:
			rec["joint_cap_end_tex"] = cfg.joint_cap_end_texture
			rec["joint_cap_end_pos"] = PFGrid.snap_vec2(b - cfg.joint_cap_end_pivot)
	return rec


func _prepare_configured_slot(slot: String, anchor: Vector2, bone_deg: float, context_tag: String = "", extra_offset: Vector2 = Vector2.ZERO) -> Dictionary:
	var cfg: PFSkinPartConfig = resolve_part_config(slot)
	if cfg == null or (cfg.texture == null and cfg.angle_entries.is_empty()):
		return {}
	var tex: Texture2D = cfg.texture
	var piv: Vector2 = cfg.pivot
	var off: Vector2 = cfg.local_offset + extra_offset
	var use_rot: bool = cfg.rotate_with_bone and bool(cfg.allowed_transforms.get("rotate", true))
	var flip_h: bool = false
	var clamped_deg: float = clampf(bone_deg, cfg.min_angle_deg, cfg.max_angle_deg)
	var atlas_idx: int = -1
	var atlas_ang: float = clamped_deg

	if not cfg.angle_entries.is_empty():
		var pair: Dictionary = _resolve_atlas_entry_with_index(slot, cfg, clamped_deg, context_tag)
		atlas_idx = int(pair.get("index", -1))
		var ent: Dictionary = pair.get("entry", {}) as Dictionary
		if not ent.is_empty():
			tex = ent.get("texture", tex) as Texture2D
			piv = ent.get("pivot", piv) as Vector2
			off += ent.get("offset", Vector2.ZERO) as Vector2
			flip_h = bool(ent.get("flip_h", false)) and cfg.allow_flip
			atlas_ang = float(ent.get("angle_deg", clamped_deg))
			use_rot = false

	if tex == null:
		return {}
	var draw_pos: Vector2 = PFGrid.snap_vec2(anchor + off)
	var rot_rad: float = 0.0
	var q_deg: float = clamped_deg
	if use_rot:
		var q_step: float = maxf(1.0, part_angle_quantize_deg) if temporal_stability_enabled else 0.1
		q_deg = roundf(clamped_deg / q_step) * q_step
		rot_rad = deg_to_rad(-q_deg)
	var draw_tl: Vector2 = PFGrid.snap_vec2(draw_pos - piv)

	var rec: Dictionary = {
		"slot": slot,
		"cfg": cfg,
		"tex": tex,
		"anchor": anchor,
		"draw_pos": draw_pos,
		"draw_tl": draw_tl,
		"piv": piv,
		"off": off,
		"use_rot": use_rot,
		"rot_rad": rot_rad,
		"flip_h": flip_h,
		"math_deg": clamped_deg,
		"quantized_deg": q_deg,
		"atlas_idx": atlas_idx,
		"atlas_angle_deg": atlas_ang,
		"context_tag": context_tag,
		"visual_offset": extra_offset,
		"joint_cap_tex": null,
		"joint_cap_pos": Vector2.ZERO,
		"joint_cap_end_tex": null,
		"joint_cap_end_pos": Vector2.ZERO,
	}
	_rp_parts[slot] = rec
	_rp_selected_textures[slot] = tex

	# Регистрируем все визуальные сокеты этой части (произвольные имена + сегменты!)
	var src_kind: String = "angle_atlas_part" if atlas_idx >= 0 else "sprite_part"
	var part_sockets: Dictionary = cfg.get_resolved_sockets(atlas_idx)
	for sk_name in part_sockets.keys():
		var sn: String = String(sk_name)
		var lpx: Vector2 = part_sockets[sk_name] as Vector2
		var cpos: Vector2 = PFSkinPartConfig.transform_local_point_to_canvas(lpx, draw_pos, piv, rot_rad, flip_h, true)
		var st_str: String = cfg.get_resolved_socket_status(sn, atlas_idx)
		_rp_visual_sockets_canvas[sn] = cpos
		_rp_socket_validity[sn] = {
			"valid": true,
			"exact_visual": st_str == "verified",
			"source": src_kind,
			"status": st_str,
			"slot": slot,
			"atlas_idx": atlas_idx,
		}
	return rec


func _prepare_boot_slot(
	slot: String,
	is_near: bool,
	sk: PFPixelSkeleton2D,
	_p: PFPixelPose,
	ankle_c: Vector2,
	heel_c: Vector2,
	sole_c: Vector2,
	toe_c: Vector2,
	foot_deg: float,
	pivot_val: float,
	contact_val: float
) -> void:
	var sfx: String = "_n" if is_near else "_f"
	var ik_active: bool = sk.near_ik_enabled if is_near else sk.far_ik_enabled
	var ground_c: Vector2 = sk.diag_near_ground_canvas if is_near else sk.diag_far_ground_canvas
	var logical_active_c: Vector2 = sk.joints.get("active_pivot" + sfx, sole_c) as Vector2
	var logical_err: float = sk.diag_near_sole_error_px if is_near else sk.diag_far_sole_error_px

	var ctx: String = "swing"
	var active_key: String = "sole"
	if contact_val >= 0.40:
		if pivot_val <= -0.35:
			ctx = "heel"
			active_key = "heel"
		elif pivot_val >= 0.35:
			ctx = "toe"
			active_key = "toe"
		else:
			ctx = "flat"
			active_key = "sole"

	var cfg: PFSkinPartConfig = resolve_part_config(slot)
	if cfg == null or (cfg.texture == null and cfg.angle_entries.is_empty()):
		# Процедурный геометрический сапог Heel/Toe
		var vis_heel: Vector2 = PFGrid.snap_vec2(heel_c)
		var vis_sole: Vector2 = PFGrid.snap_vec2(sole_c)
		var vis_toe: Vector2 = PFGrid.snap_vec2(toe_c)
		var vis_act: Vector2 = PFGrid.snap_vec2(logical_active_c)
		_rp_visual_contacts_canvas["ankle" + sfx] = PFGrid.snap_vec2(ankle_c)
		_rp_visual_contacts_canvas["heel" + sfx] = vis_heel
		_rp_visual_contacts_canvas["sole" + sfx] = vis_sole
		_rp_visual_contacts_canvas["toe" + sfx] = vis_toe
		_rp_visual_contacts_canvas["active_contact" + sfx] = vis_act
		var vis_err: float = vis_act.distance_to(ground_c) if ik_active else 0.0
		_store_boot_metrics(is_near, logical_err, vis_err, 0.0, Vector2.ZERO)
		return

	# Сначала вычисляем сырой выбор Boot Atlas (без коррекции), чтобы честно измерить Atlas Geometry Error!
	var rec: Dictionary = _prepare_configured_slot(slot, ankle_c, foot_deg, ctx)
	if rec.is_empty():
		return
	var a_idx: int = int(rec["atlas_idx"])
	var contacts: Dictionary = cfg.get_resolved_contacts(a_idx)
	var has_meta: bool = contacts.has(active_key) or contacts.has("sole")
	var src_kind: String = "angle_atlas_part" if a_idx >= 0 else "sprite_part"

	if has_meta:
		var raw_dp: Vector2 = rec["draw_pos"] as Vector2
		var piv: Vector2 = rec["piv"] as Vector2
		var rot_r: float = float(rec["rot_rad"])
		var fl_h: bool = bool(rec["flip_h"])
		var act_lpx: Vector2 = contacts.get(active_key, contacts.get("sole", piv)) as Vector2
		var raw_act_c: Vector2 = PFSkinPartConfig.transform_local_point_to_canvas(act_lpx, raw_dp, piv, rot_r, fl_h, true)
		var atlas_geom_err: float = raw_act_c.distance_to(logical_active_c)

		# Ограниченное визуальное выравнивание подошвы (НИКОГДА не меняет математическую длину костей скелета!)
		var vis_off := Vector2.ZERO
		if ik_active and contact_val >= 0.40:
			var max_off: float = cfg.get_max_visual_offset_px(a_idx)
			var dy_need: float = ground_c.y - raw_act_c.y
			var corr_y: float = clampf(dy_need, -max_off, max_off)
			if absf(corr_y) >= 0.25:
				vis_off = Vector2(0.0, roundf(corr_y))
				rec["draw_pos"] = PFGrid.snap_vec2(raw_dp + vis_off)
				rec["draw_tl"] = PFGrid.snap_vec2((rec["draw_pos"] as Vector2) - piv)
				rec["visual_offset"] = vis_off
				_rp_parts[slot] = rec

		var fin_dp: Vector2 = rec["draw_pos"] as Vector2
		for ck in ["ankle", "heel", "sole", "toe"]:
			if contacts.has(ck):
				var c_lpx: Vector2 = contacts[ck] as Vector2
				var c_canv: Vector2 = PFSkinPartConfig.transform_local_point_to_canvas(c_lpx, fin_dp, piv, rot_r, fl_h, true)
				var full_k: String = ck + sfx
				_rp_visual_contacts_canvas[full_k] = c_canv
				_rp_visual_joints_canvas[full_k] = c_canv
				var st_c: String = cfg.get_resolved_socket_status(ck, a_idx)
				_rp_socket_validity[full_k] = {
					"valid": true,
					"exact_visual": st_c == "verified",
					"source": src_kind,
					"status": st_c,
					"slot": slot,
					"atlas_idx": a_idx,
				}
		var fin_act_c: Vector2 = PFSkinPartConfig.transform_local_point_to_canvas(act_lpx, fin_dp, piv, rot_r, fl_h, true)
		_rp_visual_contacts_canvas["active_contact" + sfx] = fin_act_c
		_rp_socket_validity["active_contact" + sfx] = {
			"valid": true,
			"exact_visual": true,
			"source": src_kind,
			"status": cfg.get_resolved_socket_status(active_key, a_idx),
			"slot": slot,
			"atlas_idx": a_idx,
		}
		var vis_contact_err: float = fin_act_c.distance_to(ground_c) if ik_active else 0.0
		_store_boot_metrics(is_near, logical_err, vis_contact_err, atlas_geom_err, vis_off)
	else:
		# Нет контактных метаданных на текстуре сапога -> честный fallback с exact_visual = false!
		var vis_act_fb: Vector2 = PFGrid.snap_vec2(logical_active_c)
		_rp_visual_contacts_canvas["ankle" + sfx] = PFGrid.snap_vec2(ankle_c)
		_rp_visual_contacts_canvas["heel" + sfx] = PFGrid.snap_vec2(heel_c)
		_rp_visual_contacts_canvas["sole" + sfx] = PFGrid.snap_vec2(sole_c)
		_rp_visual_contacts_canvas["toe" + sfx] = PFGrid.snap_vec2(toe_c)
		_rp_visual_contacts_canvas["active_contact" + sfx] = vis_act_fb
		for ck2 in ["ankle", "heel", "sole", "toe", "active_contact"]:
			_rp_socket_validity[ck2 + sfx] = {
				"valid": true,
				"exact_visual": false,
				"source": "logical_fallback",
				"status": "missing",
				"slot": slot,
				"atlas_idx": a_idx,
			}
		var vis_err_fb: float = vis_act_fb.distance_to(ground_c) if ik_active else 0.0
		_store_boot_metrics(is_near, logical_err, vis_err_fb, 0.0, Vector2.ZERO)


func _store_boot_metrics(is_near: bool, logical_err: float, visual_contact_err: float, atlas_geom_err: float, vis_off: Vector2) -> void:
	if is_near:
		diag_near_visual_contact_error_px = visual_contact_err
		diag_near_atlas_geometry_error_px = atlas_geom_err
		_rp_boot_metrics["near_logical_error_px"] = logical_err
		_rp_boot_metrics["near_visual_contact_error_px"] = visual_contact_err
		_rp_boot_metrics["near_atlas_geometry_error_px"] = atlas_geom_err
		_rp_boot_metrics["near_visual_offset"] = vis_off
	else:
		diag_far_visual_contact_error_px = visual_contact_err
		diag_far_atlas_geometry_error_px = atlas_geom_err
		_rp_boot_metrics["far_logical_error_px"] = logical_err
		_rp_boot_metrics["far_visual_contact_error_px"] = visual_contact_err
		_rp_boot_metrics["far_atlas_geometry_error_px"] = atlas_geom_err
		_rp_boot_metrics["far_visual_offset"] = vis_off


## Преобразует координату предрендерного SubViewport-холста в мировые координаты с учётом flip_h!
func canvas_to_world_rendered(canvas_pos: Vector2) -> Vector2:
	var rel: Vector2 = canvas_pos - _eff_origin_px
	if _rp_facing_left:
		rel.x = -rel.x
	var base_w: Vector2 = global_position if is_inside_tree() else position
	return base_w + rel


func has_visual_socket(socket_name: String) -> bool:
	return _rendered_pose_valid and (_rp_visual_sockets_canvas.has(socket_name) or _rp_visual_contacts_canvas.has(socket_name) or _rp_visual_joints_canvas.has(socket_name))


func get_visual_socket_world(socket_name: String, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if _rendered_pose_valid:
		if _rp_visual_sockets_canvas.has(socket_name):
			return canvas_to_world_rendered(_rp_visual_sockets_canvas[socket_name] as Vector2)
		if _rp_visual_contacts_canvas.has(socket_name):
			return canvas_to_world_rendered(_rp_visual_contacts_canvas[socket_name] as Vector2)
		if _rp_visual_joints_canvas.has(socket_name):
			return canvas_to_world_rendered(_rp_visual_joints_canvas[socket_name] as Vector2)
	return fallback


func get_visual_joint_world(joint_name: String, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if _rendered_pose_valid and _rp_visual_joints_canvas.has(joint_name):
		return canvas_to_world_rendered(_rp_visual_joints_canvas[joint_name] as Vector2)
	return fallback


func get_visual_contact_world(contact_name: String, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if _rendered_pose_valid and _rp_visual_contacts_canvas.has(contact_name):
		return canvas_to_world_rendered(_rp_visual_contacts_canvas[contact_name] as Vector2)
	return fallback


func get_socket_validity(socket_name: String) -> Dictionary:
	if _rp_socket_validity.has(socket_name):
		return (_rp_socket_validity[socket_name] as Dictionary).duplicate()
	if _rendered_pose_valid and (_rp_visual_joints_canvas.has(socket_name) or _rp_visual_contacts_canvas.has(socket_name)):
		var is_proc: bool = (render_mode == SkinRenderMode.PROCEDURAL_GEOMETRY)
		return {
			"valid": true,
			"exact_visual": is_proc,
			"source": "procedural_geometry" if is_proc else "logical_snapped",
			"status": "procedural" if is_proc else "approximate",
			"slot": "",
			"atlas_idx": -1,
		}
	return {
		"valid": false,
		"exact_visual": false,
		"source": "none",
		"status": "missing",
		"slot": "",
		"atlas_idx": -1,
	}


## Read-only семплирование визуального сокета по произвольному FK-словарю суставов (для event-time geometry v4.2.1).
## ГАРАНТИЯ: НЕ изменяет _atlas_prev_idx, diag_atlas_switch_count, _rp_* и внутреннее состояние рендерера!
func sample_visual_socket_readonly(
	joints_d: Dictionary,
	socket_name: String,
	flip_h: bool,
	origin_world: Vector2
) -> Dictionary:
	if profile == null or joints_d.is_empty() or socket_name == "":
		return {"found": false}
	var orig: Vector2 = profile.origin_px
	var raw_up: Vector2 = joints_d.get("upper_pelvis", orig) as Vector2
	var snap_d: Vector2 = (PFGrid.snap_vec2(raw_up) - raw_up) if temporal_stability_enabled else Vector2.ZERO
	var to_w := func(cpos: Vector2) -> Vector2:
		var rel: Vector2 = cpos - orig
		if flip_h:
			rel.x = -rel.x
		return origin_world + rel

	var check_slot := func(slot: String, anchor: Vector2, bone_deg: float, ctx: String) -> Dictionary:
		var cfg: PFSkinPartConfig = resolve_part_config(slot)
		if cfg == null or (cfg.texture == null and cfg.angle_entries.is_empty()):
			return {}
		var clamped_deg: float = clampf(bone_deg, cfg.min_angle_deg, cfg.max_angle_deg)
		var atlas_idx: int = -1
		var piv: Vector2 = cfg.pivot
		var off: Vector2 = cfg.local_offset
		var use_rot: bool = cfg.rotate_with_bone and bool(cfg.allowed_transforms.get("rotate", true))
		var p_flip: bool = false
		if not cfg.angle_entries.is_empty():
			# Без гистерезиса и без записи в _atlas_prev_idx!
			atlas_idx = cfg.select_angle_index(clamped_deg, -1, ctx)
			if atlas_idx >= 0:
				var ent: Dictionary = cfg.angle_entries[atlas_idx] as Dictionary
				piv = ent.get("pivot", piv) as Vector2
				off += ent.get("offset", Vector2.ZERO) as Vector2
				p_flip = bool(ent.get("flip_h", false)) and cfg.allow_flip
				use_rot = false
		var part_sockets: Dictionary = cfg.get_resolved_sockets(atlas_idx)
		if not part_sockets.has(socket_name):
			return {}
		var draw_pos: Vector2 = PFGrid.snap_vec2(anchor + off)
		var rot_rad: float = 0.0
		if use_rot:
			var q_step: float = maxf(1.0, part_angle_quantize_deg) if temporal_stability_enabled else 0.1
			rot_rad = deg_to_rad(-roundf(clamped_deg / q_step) * q_step)
		var lpx: Vector2 = part_sockets[socket_name] as Vector2
		var cpos: Vector2 = PFSkinPartConfig.transform_local_point_to_canvas(lpx, draw_pos, piv, rot_rad, p_flip, true)
		var st_s: String = cfg.get_resolved_socket_status(socket_name, atlas_idx)
		return {
			"found": true,
			"world_pos": to_w.call(cpos),
			"exact_visual": st_s == "verified",
			"status": st_s,
			"source": "angle_atlas_part" if atlas_idx >= 0 else "sprite_part",
			"slot": slot,
			"atlas_idx": atlas_idx,
		}

	# 1. Оружие
	if joints_d.has("item_anchor"):
		var r_w: Dictionary = check_slot.call("weapon", (joints_d["item_anchor"] as Vector2) + snap_d, float(joints_d.get("item_angle_deg", 0.0)), "")
		if not r_w.is_empty():
			return r_w
	# 2. Торс и голова
	var lean_d: float = float(joints_d.get("lean_deg", 0.0))
	var r_t: Dictionary = check_slot.call("torso", raw_up + snap_d, lean_d, "")
	if not r_t.is_empty():
		return r_t
	# 3. Кастомные части в profile.part_configs
	for custom_slot in profile.part_configs.keys():
		var csn: String = String(custom_slot)
		if csn in ["weapon", "torso"]:
			continue
		var ccfg: PFSkinPartConfig = resolve_part_config(csn)
		if ccfg == null:
			continue
		var anch_j: String = String(ccfg.allowed_transforms.get("anchor_joint", "pelvis"))
		var anch_pt: Vector2 = (joints_d.get(anch_j, raw_up) as Vector2) + snap_d
		var r_c: Dictionary = check_slot.call(csn, anch_pt, lean_d, "")
		if not r_c.is_empty():
			return r_c
	# 4. Контакты стоп в FK (приблизительная оценка без IK!)
	for ck in ["active_contact_n", "sole_n", "heel_n", "toe_n", "active_contact_f", "sole_f", "heel_f", "toe_f"]:
		if socket_name == ck:
			var j_key: String = "active_pivot_n" if ck == "active_contact_n" else ("active_pivot_f" if ck == "active_contact_f" else ck)
			if joints_d.has(j_key):
				return {
					"found": true,
					"world_pos": to_w.call(PFGrid.snap_vec2(joints_d[j_key] as Vector2)),
					"exact_visual": false,
					"status": "approximate",
					"source": "fk_sampled_contact",
					"slot": "",
					"atlas_idx": -1,
				}
	return {"found": false}


func get_rendered_pose_snapshot() -> Dictionary:
	var vis_joints_w: Dictionary = {}
	for k in _rp_visual_joints_canvas.keys():
		vis_joints_w[k] = canvas_to_world_rendered(_rp_visual_joints_canvas[k] as Vector2)
	var vis_sockets_w: Dictionary = {}
	for k in _rp_visual_sockets_canvas.keys():
		vis_sockets_w[k] = canvas_to_world_rendered(_rp_visual_sockets_canvas[k] as Vector2)
	var vis_contacts_w: Dictionary = {}
	for k in _rp_visual_contacts_canvas.keys():
		vis_contacts_w[k] = canvas_to_world_rendered(_rp_visual_contacts_canvas[k] as Vector2)
	var part_xforms: Dictionary = {}
	for slot in _rp_parts.keys():
		var r: Dictionary = _rp_parts[slot] as Dictionary
		part_xforms[slot] = {
			"draw_pos": r["draw_pos"],
			"draw_tl": r["draw_tl"],
			"rot_rad": r["rot_rad"],
			"flip_h": r["flip_h"],
			"atlas_idx": r["atlas_idx"],
			"atlas_angle_deg": r["atlas_angle_deg"],
			"math_deg": r["math_deg"],
			"context_tag": r["context_tag"],
			"visual_offset": r["visual_offset"],
		}
	return {
		"valid": _rendered_pose_valid,
		"pass_id": _rendered_pose_pass_id,
		"render_mode": render_mode,
		"facing_left": _rp_facing_left,
		"override_active": _rp_override_active,
		"selected_textures": _rp_selected_textures.duplicate(),
		"part_transforms": part_xforms,
		"visual_joints_world": vis_joints_w,
		"visual_sockets_world": vis_sockets_w,
		"visual_contacts_world": vis_contacts_w,
		"socket_validity": _rp_socket_validity.duplicate(true),
		"boot_metrics": _rp_boot_metrics.duplicate(),
		"draw_atlas_resolves": diag_draw_atlas_resolves,
	}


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


# ============================================================================== ВНУТРЕННИЙ ХОЛСТ СКИННИНГА (1:1 В SUBVIEWPORT — ЧИТАЕТ ТОЛЬКО ПРЕДРЕНДЕРНЫЙ БУФЕР!)
class _PFSkinCanvas extends Node2D:
	var owner_skin: PFPixelSkin2D = null

	func _draw() -> void:
		if owner_skin == null or owner_skin.profile == null:
			return
		var sk: PFPixelSkeleton2D = owner_skin.get_skeleton()
		if sk == null:
			return
		if not owner_skin._rendered_pose_valid:
			owner_skin.diag_draw_atlas_resolves += 1
			owner_skin.prepare_rendered_pose(sk, null)
			if not owner_skin._rendered_pose_valid:
				return
		var prof: PFRigProfile = owner_skin.profile

		# РЕЖИМ 4: FULL FRAME OVERRIDE (читается строго из предрендерного буфера!)
		if owner_skin._rp_override_active and owner_skin._rp_override_tex != null:
			draw_texture(owner_skin._rp_override_tex, owner_skin._rp_override_dst)
			return

		if sk.joints.is_empty():
			return
		var p: PFPixelPose = sk.current_pose if sk.current_pose != null else PFPixelPose.new()
		var j: Dictionary = sk.joints
		var snap_d: Vector2 = owner_skin._rp_snap_delta
		var up_pelvis: Vector2 = (j["upper_pelvis"] as Vector2) + snap_d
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

		# 1. Дальняя рука (+ кисть, если задана в Rendered Pose!)
		_draw_prepared_limb("upper_arm_far", sh_f, el_f, prof.r_upper_arm, prof.r_forearm, prof.coat_far, prof.coat_dark)
		_draw_prepared_limb("forearm_far", el_f, ha_f, prof.r_forearm, prof.r_forearm * 0.9, prof.leather_dark, prof.leather_mid)
		_draw_prepared_part_only("hand_far")
		if prof.has_bracelet and p.accent_glow > 0.05:
			var glow_col: Color = prof.accent_color.lightened(clampf(p.accent_glow * 0.28, 0.0, 0.5))
			draw_rect(Rect2(PFGrid.snap_vec2(ha_f) - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), glow_col)

		# 2. Предмет за телом
		if p.item_hand != 3 and not p.item_front:
			_draw_weapon(j, p, prof, snap_d)

		# 3. Дальняя нога + сапог (строго из предрендерного буфера!)
		_draw_prepared_limb("thigh_far", hip_f, kn_f, prof.r_thigh, prof.r_shin, prof.cloth_dark, prof.cloth_mid)
		_draw_prepared_limb("shin_far", kn_f, an_f, prof.r_shin, prof.r_boot * 0.85, prof.leather_dark, prof.leather_mid)
		_draw_prepared_boot("boot_far", an_f, j.get("heel_f", an_f) as Vector2, j.get("toe_f", an_f) as Vector2, float(j["foot_deg_f"]), prof.leather_dark, prof.leather_mid)

		# 4. Развевающаяся задняя пола плаща
		if prof.has_coat_tail:
			_draw_coat_tail(sk.get_coat_points_canvas(), prof)

		# 5. Ближняя нога + сапог + накладка таза (pelvis)
		_draw_prepared_limb("thigh_near", hip_n, kn_n, prof.r_thigh, prof.r_shin, prof.cloth_mid, prof.cloth_light)
		_draw_prepared_limb("shin_near", kn_n, an_n, prof.r_shin, prof.r_boot * 0.88, prof.leather_mid, prof.leather_light)
		_draw_prepared_boot("boot_near", an_n, j.get("heel_n", an_n) as Vector2, j.get("toe_n", an_n) as Vector2, float(j["foot_deg_n"]), prof.leather_mid, prof.leather_light)
		_draw_prepared_part_only("pelvis")

		# 6. Торс (из предрендерного буфера или процедурный вощёный плащ)
		if not _draw_prepared_part_only("torso"):
			_draw_torso(up_pelvis, fw, up, prof)

		# 7. Голова (из предрендерного буфера без пересчёта гистерезиса в _draw!)
		if not _draw_prepared_part_only("head"):
			if owner_skin._rp_head_tex_fallback != null:
				draw_texture(owner_skin._rp_head_tex_fallback, owner_skin._rp_head_draw_pos)
			if prof.head_style == 0:
				var hlag: Vector2 = j["hair_lag"] as Vector2
				var bun_p: Vector2 = PFGrid.snap_vec2(neck + Vector2(-5.5 - hlag.x * 0.6, -7.2 + hlag.y * 0.5))
				draw_circle(bun_p, 2.4, prof.hair_mid)
				draw_rect(Rect2(bun_p + Vector2(-1.0, -2.0), Vector2(2.0, 1.0)), prof.hair_light)

		# 8. Ближняя рука + разделитель + joint cap на плече + кисть + нефритовый браслет
		if not owner_skin._rp_parts.has("upper_arm_near"):
			_draw_capsule(sh_n + Vector2(0.0, 0.8), el_n + Vector2(0.0, 0.8), prof.r_upper_arm + 0.35, prof.r_forearm + 0.35, prof.coat_far, prof.coat_far)
		_draw_prepared_limb("upper_arm_near", sh_n, el_n, prof.r_upper_arm, prof.r_forearm, prof.coat_mid, prof.coat_light)
		_draw_prepared_limb("forearm_near", el_n, ha_n, prof.r_forearm, prof.r_forearm * 0.92, prof.leather_mid, prof.leather_light)
		_draw_prepared_part_only("hand_near")
		if prof.has_bracelet and p.accent_glow > 0.05:
			var wrist_n: Vector2 = el_n.lerp(ha_n, 0.72)
			var br_col: Color = prof.accent_color.lightened(clampf(p.accent_glow * 0.28, 0.0, 0.45))
			draw_rect(Rect2(PFGrid.snap_vec2(wrist_n) - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), br_col)
		if owner_skin._rp_parts.has("torso"):
			var t_rec: Dictionary = owner_skin._rp_parts["torso"] as Dictionary
			var cap_t: Texture2D = t_rec.get("joint_cap_tex", null) as Texture2D
			if cap_t != null:
				draw_texture(cap_t, t_rec["joint_cap_pos"] as Vector2)

		# 9. Предмет (строго из предрендерного буфера!) и серп-смаз, синхронизированный с фактическим сокетом оружия
		if p.item_hand != 3 and p.item_front:
			_draw_weapon(j, p, prof, snap_d)
			if p.smear_alpha > 0.08:
				_draw_smear_arc(j, p, prof)

	func _draw_prepared_record(rec: Dictionary) -> void:
		var tex: Texture2D = rec.get("tex", null) as Texture2D
		if tex == null:
			return
		var use_rot: bool = bool(rec.get("use_rot", false))
		var flip_h: bool = bool(rec.get("flip_h", false))
		if use_rot or flip_h:
			var dp: Vector2 = rec["draw_pos"] as Vector2
			var piv: Vector2 = rec["piv"] as Vector2
			var rot_r: float = float(rec.get("rot_rad", 0.0))
			draw_set_transform(dp, rot_r, Vector2(-1.0 if flip_h else 1.0, 1.0))
			draw_texture(tex, -piv)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			draw_texture(tex, rec["draw_tl"] as Vector2)

	func _draw_prepared_part_only(slot: String) -> bool:
		if not owner_skin._rp_parts.has(slot):
			return false
		var rec: Dictionary = owner_skin._rp_parts[slot] as Dictionary
		_draw_prepared_record(rec)
		return true

	func _draw_prepared_limb(slot: String, a: Vector2, b: Vector2, r0: float, r1: float, base_col: Color, lit_col: Color) -> void:
		if owner_skin._rp_parts.has(slot):
			var rec: Dictionary = owner_skin._rp_parts[slot] as Dictionary
			_draw_prepared_record(rec)
			var c_start: Texture2D = rec.get("joint_cap_tex", null) as Texture2D
			if c_start != null:
				draw_texture(c_start, rec["joint_cap_pos"] as Vector2)
			var c_end: Texture2D = rec.get("joint_cap_end_tex", null) as Texture2D
			if c_end != null:
				draw_texture(c_end, rec["joint_cap_end_pos"] as Vector2)
			return
		_draw_capsule(a, b, r0, r1, base_col, lit_col)

	func _draw_prepared_boot(
		slot: String,
		ankle: Vector2,
		heel: Vector2,
		toe: Vector2,
		foot_deg: float,
		dark_c: Color,
		mid_c: Color
	) -> void:
		if _draw_prepared_part_only(slot):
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
		if _draw_prepared_part_only("weapon"):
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
		var pivot: Vector2 = (j["shoulder_n"] as Vector2) + owner_skin._rp_snap_delta
		var tip: Vector2 = owner_skin._rp_weapon_tip_canvas if owner_skin._rendered_pose_valid else (j["item_tip"] as Vector2)
		var outer_r: float = clampf(pivot.distance_to(tip), 15.0, 28.0)
		var cur_ang: float = owner_skin._rp_weapon_angle_deg if owner_skin._rendered_pose_valid else float(j["item_angle_deg"])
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
