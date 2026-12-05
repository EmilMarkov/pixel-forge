@tool
class_name PFExpPixelSkin2DV2
extends Node2D
## Experimental Pixel Skinning Renderer v2 (Mira D — Artistic Quality Refinement).
##
## Сосуществует рядом с v1 (`PFExpPixelSkin2D`), читает строго ту же рассчитанную логическую позу
## существующего `PFPixelSkeleton2D` и поддерживает оба набора ассетов:
##   - `use_v1_assets = true`  -> Renderer-only сравнение на 100% одинаковых текстурах v1 (§33, §55)!
##   - `use_v1_assets = false` -> Best Artistic Result с улучшенными переиспользуемыми частями v2!
##
## Основные улучшения v2 относительно v1:
## 1) 4x4 стратифицированный суперсэмплинг (16 субпикселей) + детерминированный center-weighted Mode Voting
##    -> убирает эрозию тонких конечностей и субпиксельное мерцание при медленном движении (§§27-30).
## 2) Pose-dependent Anatomical Width Profiles + Shoulder Girdle & Hip Gusset Correction (§§8-15):
##    - ступенчатая толщина вдоль кости (плечо/бицепс/локоть/предплечье, бедро/колено/икра/отворот сапога);
##    - раздельная коррекция внешней (анатомический сустав) и внутренней (биссекторная складка ткани) сторон сгиба;
##    - защита талии от пережатия при сильных наклонах, прогибе и перекате.
## 3) Pixel-Aware View Morphing (§§16-19):
##    - 5 ракурсов торса (back34 / back_mid / side / front_mid / front34) + непрерывный цилиндрический
##      Landmark Warp деталей груди/ремня/борта между порогами (0 crossfade-мыла, 0 резкого щелчка!).
## 4) Part-Local Segment Occlusion (§§20-22):
##    - бесшовное разделение проксимального и дистального сегмента руки (`u_seg_mask`), когда предплечье
##      пересекает корпус, и честный хват ближней кисти ПОВЕРХ рукояти камертона!
## 5) Joint-Aware Composite Shading (§23, §31):
##    - мягкое 1-2 ступенчатое затенение перекрытий по LUT вместо резких чёрных «вырезок»;
##    - деликатный контровой свет СТРОГО по верхней спине плаща и волос (убраны яркие ободки на ногах/пучке);
##    - честный режим `deformation_only` (отключает Relight, Inner Separation и Rim Light).
## 6) Анатомическая посадка пучка волос (убран 1px отрыв пучка от затылка из v1).

const LIMB_SHADER_V2 := "res://experiments/pixel_skinning/renderer_v2/pf_exp_limb_skin_v2.gdshader"
const RIGID_SHADER_V2 := "res://experiments/pixel_skinning/renderer_v2/pf_exp_rigid_rotsprite_v2.gdshader"
const COMP_SHADER_V2 := "res://experiments/pixel_skinning/renderer_v2/pf_exp_composite_v2.gdshader"

const PID_ARM_FAR := 1.0
const PID_WEAPON_BACK := 2.0
const PID_LEG_FAR := 3.0
const PID_COAT_TAIL := 4.0
const PID_TOOL_BAG := 5.0
const PID_LEG_NEAR := 6.0
const PID_TORSO := 7.0
const PID_HEAD := 8.0
const PID_ARM_NEAR := 9.0
const PID_CAPELET := 10.0
const PID_WEAPON_FRONT := 11.0

@export var skeleton_path: NodePath = NodePath("")
@export var use_v1_assets: bool = false
@export var canvas_size: Vector2i = Vector2i(112, 104)
@export var origin_px: Vector2 = Vector2(56.0, 94.0)
@export var manual_pipeline_mode: bool = true

@export var body_yaw_deg: float = 0.0
@export var spine_arch_px: float = 0.0
@export var bag_lag: Vector2 = Vector2.ZERO

@export var enable_relight: bool = true
@export var enable_inner_sep: bool = true
@export var enable_rim: bool = true
@export var deformation_only: bool = false

var _skeleton: PFPixelSkeleton2D = null
var _rig: PFExpPartRigV2 = null
var _limb_shader: Shader = null
var _rigid_shader: Shader = null
var _comp_shader: Shader = null

var _color_vp: SubViewport = null
var _id_vp: SubViewport = null
var _out_sprite: Sprite2D = null
var _comp_mat: ShaderMaterial = null
var _layers: Dictionary = {}

var diag_last_update_usec: int = 0
var diag_total_updates: int = 0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_bind_skeleton()
	var dir_p: String = PFExpPartRigV2.V1_PARTS_DIR if use_v1_assets else PFExpPartRigV2.V2_PARTS_DIR
	_rig = PFExpPartRigV2.get_or_load(dir_p)
	_limb_shader = ResourceLoader.load(LIMB_SHADER_V2) as Shader
	_rigid_shader = ResourceLoader.load(RIGID_SHADER_V2) as Shader
	_comp_shader = ResourceLoader.load(COMP_SHADER_V2) as Shader
	_ensure_pipeline()
	if not manual_pipeline_mode:
		sync_and_redraw()


func _process(_delta: float) -> void:
	if manual_pipeline_mode:
		return
	sync_and_redraw()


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


func get_skeleton() -> PFPixelSkeleton2D:
	if _skeleton == null or not is_instance_valid(_skeleton):
		_bind_skeleton()
	return _skeleton


func get_output_sprite() -> Sprite2D:
	return _out_sprite


func get_rig() -> PFExpPartRigV2:
	return _rig


func get_color_viewport() -> SubViewport:
	return _color_vp


func get_id_viewport() -> SubViewport:
	return _id_vp


func _ensure_pipeline() -> void:
	if _color_vp == null:
		_color_vp = _make_subviewport("_ExpV2ColorVP")
		add_child(_color_vp)
	if _id_vp == null:
		_id_vp = _make_subviewport("_ExpV2IdVP")
		add_child(_id_vp)

	if _layers.is_empty():
		var defs: Array[Array] = [
			["arm_far", "limb"],
			["arm_far_dist", "limb"], # опциональный передний сегмент дальней руки для Part-Local Occlusion (§21)
			["hand_far", "rigid"],
			["weapon_back", "rigid"],
			["leg_far", "limb"],
			["boot_far", "rigid"],
			["coat_tail", "limb"],
			["tool_bag", "rigid"],
			["leg_near", "limb"],
			["boot_near", "rigid"],
			["torso", "limb"],
			["hair_bun", "rigid"],
			["head", "rigid"],
			["arm_near", "limb"],
			["capelet", "limb"],
			["weapon_front", "rigid"],
			["hand_near", "rigid"], # кисть поверх рукояти камертона при переднем хвате!
		]
		for d in defs:
			_create_layer(String(d[0]), String(d[1]))

	if _out_sprite == null:
		_out_sprite = Sprite2D.new()
		_out_sprite.name = "_ExpV2SkinOutput"
		_out_sprite.centered = false
		_out_sprite.offset = -origin_px
		PFGrid.apply_nearest(_out_sprite)
		_comp_mat = ShaderMaterial.new()
		_comp_mat.shader = _comp_shader
		_comp_mat.set_shader_parameter("u_id_tex", _id_vp.get_texture())
		if _rig != null and _rig.palette_lut != null:
			_comp_mat.set_shader_parameter("u_palette_lut", _rig.palette_lut)
		_out_sprite.material = _comp_mat
		_out_sprite.texture = _color_vp.get_texture()
		add_child(_out_sprite)


func _make_subviewport(vp_name: String) -> SubViewport:
	var vp := SubViewport.new()
	vp.name = vp_name
	vp.size = canvas_size
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	vp.msaa_2d = Viewport.MSAA_DISABLED
	vp.snap_2d_transforms_to_pixel = false
	return vp


func _create_layer(slot: String, kind: String) -> void:
	var sh: Shader = _limb_shader if kind == "limb" else _rigid_shader
	var c_mat := ShaderMaterial.new()
	c_mat.shader = sh
	var i_mat := ShaderMaterial.new()
	i_mat.shader = sh
	for m in [c_mat, i_mat]:
		m.set_shader_parameter("u_canvas_size", Vector2(float(canvas_size.x), float(canvas_size.y)))
		if _rig != null and _rig.palette_lut != null:
			m.set_shader_parameter("u_palette_lut", _rig.palette_lut)
	c_mat.set_shader_parameter("u_id_pass", 0)
	i_mat.set_shader_parameter("u_id_pass", 1)

	var c_rect := ColorRect.new()
	c_rect.name = "C_" + slot
	c_rect.position = Vector2.ZERO
	c_rect.size = Vector2(float(canvas_size.x), float(canvas_size.y))
	c_rect.color = Color.WHITE
	c_rect.material = c_mat
	_color_vp.add_child(c_rect)

	var i_rect := ColorRect.new()
	i_rect.name = "I_" + slot
	i_rect.position = Vector2.ZERO
	i_rect.size = Vector2(float(canvas_size.x), float(canvas_size.y))
	i_rect.color = Color.WHITE
	i_rect.material = i_mat
	_id_vp.add_child(i_rect)

	_layers[slot] = {
		"color_rect": c_rect,
		"id_rect": i_rect,
		"color_mat": c_mat,
		"id_mat": i_mat,
		"kind": kind,
	}


func _set_both(slot: String, param: String, val: Variant) -> void:
	var ld: Dictionary = _layers[slot] as Dictionary
	(ld["color_mat"] as ShaderMaterial).set_shader_parameter(param, val)
	(ld["id_mat"] as ShaderMaterial).set_shader_parameter(param, val)


func _set_vis(slot: String, vis: bool) -> void:
	var ld: Dictionary = _layers[slot] as Dictionary
	(ld["color_rect"] as ColorRect).visible = vis
	(ld["id_rect"] as ColorRect).visible = vis


func _set_z_limb(slot: String, z_val: int, d_prox: float, d_dist: float, part_id: float, sep_mode: float) -> void:
	var ld: Dictionary = _layers[slot] as Dictionary
	(ld["color_rect"] as ColorRect).z_index = z_val
	(ld["id_rect"] as ColorRect).z_index = z_val
	_set_both(slot, "u_depth_proximal", d_prox)
	_set_both(slot, "u_depth_distal", d_dist)
	_set_both(slot, "u_part_id", part_id)
	_set_both(slot, "u_sep_mode", sep_mode)


func _set_z_rigid(slot: String, z_val: int, depth_rank: float, part_id: float, sep_mode: float) -> void:
	var ld: Dictionary = _layers[slot] as Dictionary
	(ld["color_rect"] as ColorRect).z_index = z_val
	(ld["id_rect"] as ColorRect).z_index = z_val
	_set_both(slot, "u_depth_rank", depth_rank)
	_set_both(slot, "u_part_id", part_id)
	_set_both(slot, "u_sep_mode", sep_mode)


func _set_tex(slot: String, part_name: String) -> void:
	var t: ImageTexture = _rig.get_tex(part_name)
	var mt: ImageTexture = _rig.get_mask_tex(part_name)
	var sz: Vector2 = _rig.get_size_1x(part_name)
	_set_both(slot, "u_part_tex", t)
	_set_both(slot, "u_src_size_1x", sz)
	if mt != null:
		_set_both(slot, "u_has_feature_mask", 1)
		_set_both(slot, "u_feature_mask_tex", mt)
	else:
		_set_both(slot, "u_has_feature_mask", 0)


static func _bbox_pts(pts: Array[Vector2], margin: float, csize: Vector2i) -> Vector4:
	var min_x: float = 9999.0
	var min_y: float = 9999.0
	var max_x: float = -9999.0
	var max_y: float = -9999.0
	for p in pts:
		min_x = minf(min_x, p.x)
		min_y = minf(min_y, p.y)
		max_x = maxf(max_x, p.x)
		max_y = maxf(max_y, p.y)
	return Vector4(
		clampf(floorf(min_x - margin), 0.0, float(csize.x)),
		clampf(floorf(min_y - margin), 0.0, float(csize.y)),
		clampf(ceilf(max_x + margin), 0.0, float(csize.x)),
		clampf(ceilf(max_y + margin), 0.0, float(csize.y))
	)


func _cfg_2bone(
	slot: String,
	part_name: String,
	meta_key: String,
	p0: Vector2,
	p1: Vector2,
	p2: Vector2,
	normal_flip: float,
	swap_uv: int,
	w_prof: Vector4,
	bend_comp: float,
	root_gusset: float,
	yaw_warp: float,
	joint_round: float,
	outer_bulge: float,
	crease_str: float,
	relight_str: float,
	alpha_thr: int,
	facing_sign: float,
	seg_mask: int = 0
) -> void:
	_set_vis(slot, true)
	_set_tex(slot, part_name)
	var m: Dictionary = _rig.meta.get(meta_key, {}) as Dictionary
	var eff_relight: float = 0.0 if (deformation_only or not enable_relight) else relight_str
	_set_both(slot, "u_mode", 0)
	_set_both(slot, "u_seg_mask", seg_mask)
	_set_both(slot, "u_p0", p0)
	_set_both(slot, "u_p1", p1)
	_set_both(slot, "u_p2", p2)
	_set_both(slot, "u_tex_u_start", float(m.get("u_start", 2.0)))
	_set_both(slot, "u_tex_u_joint", float(m.get("u_joint", 10.0)))
	_set_both(slot, "u_tex_u_end", float(m.get("u_end", 18.0)))
	_set_both(slot, "u_tex_v_center", float(m.get("v_center", 5.5)))
	_set_both(slot, "u_pad_start", float(m.get("pad_start", 1.8)))
	_set_both(slot, "u_pad_end", float(m.get("pad_end", 1.8)))
	_set_both(slot, "u_normal_flip", normal_flip)
	_set_both(slot, "u_swap_uv", swap_uv)
	_set_both(slot, "u_width_profile", w_prof)
	_set_both(slot, "u_bend_thickness_comp", bend_comp)
	_set_both(slot, "u_root_gusset", root_gusset)
	_set_both(slot, "u_yaw_warp_px", yaw_warp)
	_set_both(slot, "u_joint_roundness", joint_round)
	_set_both(slot, "u_outer_cap_bulge", outer_bulge)
	_set_both(slot, "u_crease_strength", 0.0 if deformation_only else crease_str)
	_set_both(slot, "u_relight_strength", eff_relight)
	_set_both(slot, "u_alpha_threshold", alpha_thr)
	_set_both(slot, "u_facing_sign", facing_sign)
	var max_w: float = maxf(maxf(w_prof.x, w_prof.y), maxf(w_prof.z, w_prof.w)) + bend_comp + root_gusset
	var margin: float = maxf(9.0, max_w * 7.5 + maxf(float(m.get("pad_start", 2.0)), float(m.get("pad_end", 2.0))))
	_set_both(slot, "u_bbox", _bbox_pts([p0, p1, p2], margin, canvas_size))


func _cfg_4chain(slot: String, part_name: String, meta_key: String, pts: PackedVector2Array, w_top: float, w_bot: float, facing_sign: float) -> void:
	if pts.size() < 4:
		_set_vis(slot, false)
		return
	_set_vis(slot, true)
	_set_tex(slot, part_name)
	var m: Dictionary = _rig.meta.get(meta_key, {}) as Dictionary
	var eff_relight: float = 0.0 if (deformation_only or not enable_relight) else 0.42
	_set_both(slot, "u_mode", 1)
	_set_both(slot, "u_seg_mask", 0)
	_set_both(slot, "u_p0", pts[0])
	_set_both(slot, "u_p1", pts[1])
	_set_both(slot, "u_p2", pts[2])
	_set_both(slot, "u_p3", pts[3])
	_set_both(slot, "u_tex_u_start", float(m.get("u_start", 1.5)))
	_set_both(slot, "u_tex_u_end", float(m.get("u_end", 17.5)))
	_set_both(slot, "u_tex_v_center", float(m.get("v_center", 4.5)))
	_set_both(slot, "u_pad_start", float(m.get("pad_start", 1.2)))
	_set_both(slot, "u_pad_end", float(m.get("pad_end", 1.5)))
	_set_both(slot, "u_normal_flip", 1.0)
	_set_both(slot, "u_swap_uv", 0)
	_set_both(slot, "u_width_profile", Vector4(w_top, w_top, w_bot, w_bot))
	_set_both(slot, "u_relight_strength", eff_relight)
	_set_both(slot, "u_alpha_threshold", 7)
	_set_both(slot, "u_facing_sign", facing_sign)
	_set_both(slot, "u_bbox", _bbox_pts([pts[0], pts[1], pts[2], pts[3]], 8.5, canvas_size))


func _cfg_rigid(
	slot: String,
	part_name: String,
	pos: Vector2,
	pivot: Vector2,
	rot_rad: float,
	flip_x: float = 1.0,
	alpha_thr: int = 7,
	thin_thr: int = 4,
	preserve_eye: float = 0.0
) -> void:
	_set_vis(slot, true)
	_set_tex(slot, part_name)
	var sz: Vector2 = _rig.get_size_1x(part_name)
	_set_both(slot, "u_pos", pos)
	_set_both(slot, "u_pivot", pivot)
	_set_both(slot, "u_rot_rad", rot_rad)
	_set_both(slot, "u_flip_x", flip_x)
	_set_both(slot, "u_alpha_threshold", alpha_thr)
	_set_both(slot, "u_thin_alpha_threshold", thin_thr)
	_set_both(slot, "u_preserve_dark_eye", preserve_eye)
	var r: float = maxf(sz.x, sz.y) + 2.5
	_set_both(slot, "u_bbox", _bbox_pts([pos], r, canvas_size))


## Детерминированный выбор ракурса торса + непрерывный цилиндрический сдвиг u_yaw_warp_px (§16-18).
## Полностью детерминирован от текущей позы (0 шлейфов и 0 зависимости от истории кадров, §28!).
func _resolve_torso_view_and_warp(yaw_norm: float) -> Dictionary:
	if _rig.has_mid_torso_views:
		# 5 переиспользуемых ракурсов: back34 (-75°) | back_mid (-40°) | side (0°) | front_mid (+36°) | front34 (+68°)
		if yaw_norm <= -56.0:
			return {"view": "torso_back34", "warp": clampf((yaw_norm + 75.0) * 0.055, -1.4, 1.4), "is_back": true, "is_front": false}
		elif yaw_norm <= -22.0:
			return {"view": "torso_back_mid", "warp": clampf((yaw_norm + 40.0) * 0.065, -1.5, 1.5), "is_back": true, "is_front": false}
		elif yaw_norm < 20.0:
			return {"view": "torso_side", "warp": clampf(yaw_norm * 0.075, -1.5, 1.5), "is_back": false, "is_front": false}
		elif yaw_norm < 52.0:
			return {"view": "torso_front_mid", "warp": clampf((yaw_norm - 36.0) * 0.065, -1.5, 1.5), "is_back": false, "is_front": true}
		else:
			return {"view": "torso_front34", "warp": clampf((yaw_norm - 68.0) * 0.055, -1.4, 1.4), "is_back": false, "is_front": true}
	else:
		# Честный fallback на 3 текстуры v1 + плавный цилиндрический warp для Renderer-only сравнения!
		if yaw_norm < -32.0:
			return {"view": "torso_back34", "warp": clampf((yaw_norm + 65.0) * 0.055, -1.6, 1.6), "is_back": true, "is_front": false}
		elif yaw_norm > 32.0:
			return {"view": "torso_front34", "warp": clampf((yaw_norm - 58.0) * 0.055, -1.6, 1.6), "is_back": false, "is_front": true}
		else:
			return {"view": "torso_side", "warp": clampf(yaw_norm * 0.065, -1.8, 1.8), "is_back": false, "is_front": false}


func sync_and_redraw() -> void:
	var t0: int = Time.get_ticks_usec()
	var sk: PFPixelSkeleton2D = get_skeleton()
	if sk == null or sk.joints.is_empty() or _rig == null or _layers.is_empty():
		return

	var j: Dictionary = sk.joints
	var p: PFPixelPose = sk.current_pose if sk.current_pose != null else PFPixelPose.new()
	var facing_sign: float = -1.0 if sk.facing_left else 1.0

	if _out_sprite != null:
		_out_sprite.flip_h = sk.facing_left
		_out_sprite.offset = -origin_px
	if _comp_mat != null:
		_comp_mat.set_shader_parameter("u_inner_sep_enabled", 1.0 if (enable_inner_sep and not deformation_only) else 0.0)
		_comp_mat.set_shader_parameter("u_rim_enabled", 1.0 if (enable_rim and not deformation_only) else 0.0)
		_comp_mat.set_shader_parameter("u_deformation_only", 1.0 if deformation_only else 0.0)

	var raw_up_pelvis: Vector2 = j["upper_pelvis"] as Vector2
	var snap_d: Vector2 = PFGrid.snap_vec2(raw_up_pelvis) - raw_up_pelvis

	var up_pelvis: Vector2 = raw_up_pelvis + snap_d
	var neck: Vector2 = (j["neck"] as Vector2) + snap_d
	var fw: Vector2 = j["fw"] as Vector2
	var up: Vector2 = j["up"] as Vector2
	var lean_deg: float = float(j["lean_deg"])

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

	var yaw_norm: float = fposmod(body_yaw_deg + 180.0, 360.0) - 180.0
	var is_flipped_yaw: bool = absf(yaw_norm) >= 135.0
	var tv: Dictionary = _resolve_torso_view_and_warp(yaw_norm)
	var torso_view: String = String(tv["view"])
	var torso_warp: float = float(tv["warp"])
	var is_back_turn: bool = bool(tv["is_back"]) and not is_flipped_yaw
	var is_front_turn: bool = bool(tv["is_front"]) and not is_flipped_yaw
	var is_deep_back: bool = yaw_norm <= -50.0 and not is_flipped_yaw

	# ========================================================================== ДИНАМИЧЕСКАЯ КОМПОЗИЦИЯ И PART-LOCAL OCCLUSION (§§20-22)
	var z_arm_f: int = 10
	var z_wpn_b: int = 16
	var z_leg_f: int = 20
	var z_tail: int = 26
	var z_bag: int = 29
	var z_leg_n: int = 36
	var z_torso: int = 46
	var z_bun: int = 51
	var z_head: int = 56
	var z_arm_n: int = 66
	var z_cape: int = 72
	var z_wpn_f: int = 84
	var z_hand_n: int = 88 # кисть охватывает рукоять камертона ПОВЕРХ оружия (как на ручном спрайте!)

	if is_deep_back:
		# Глубокий разворот спиной: плащ, сумка и затылок с пучком выходят вперёд, руки меняют глубину
		z_arm_n = 14
		z_hand_n = 15
		z_arm_f = 64
		z_torso = 44
		z_cape = 52
		z_tail = 56
		z_bag = 58
		z_head = 60
		z_bun = 62
	elif is_back_turn:
		# Переходный ракурс back_mid: плащ и сумка сдвигаются к переднему плану плавно, без скачка головы
		z_arm_n = 18
		z_hand_n = 19
		z_arm_f = 62
		z_torso = 44
		z_cape = 54
		z_tail = 52
		z_bag = 55
		z_head = 58
		z_bun = 60
	elif is_flipped_yaw:
		z_arm_n = 12
		z_hand_n = 13
		z_arm_f = 66
		z_leg_n = 20
		z_leg_f = 36

	# Высокий мах ногой перед корпусом (например, Aerial Reversal Kick или высокий подъём колена к груди!):
	# Ближняя нога, поднятая выше горизонта таза (hip_deg > 72°), естественно выходит поверх нижней полы торса!
	var norm_leg_n: float = fposmod(p.leg_near.x + 180.0, 360.0) - 180.0
	if norm_leg_n > 68.0 and absf(lean_deg) < 65.0 and not is_deep_back:
		z_leg_n = 50 # высоко поднятая ударная нога читаемо проходит перед подолом плаща!

	# В глубоком перекате голова остаётся читаемой поверх пелерины и не «проваливается» в плечо
	var arm_n_raised: float = clampf((p.arm_near.x - 42.0) / 85.0, 0.0, 1.0)
	if arm_n_raised > 0.60 and not is_back_turn:
		z_cape = 60
	if absf(lean_deg) > 70.0 and not is_back_turn:
		z_head = 76
		z_bun = 74

	# Part-Local Occlusion для дальней руки (§21):
	# Когда дальняя рука сильно вытягивается вперёд/вниз перед корпусом (например, опора на землю или баланс в ударе),
	# плечо остаётся ЗА торсом (`z=10`), а предплечье и кисть бесшовно выходят ПЕРЕД торсом (`z=63`)!
	var far_forearm_in_front: bool = (not is_back_turn) and (not is_flipped_yaw) and (p.arm_far.x > 64.0 and (ha_f.x - up_pelvis.x) > 5.0 and absf(lean_deg) < 70.0)
	var z_hand_f: int = (64 if far_forearm_in_front else (z_arm_f + 1))

	if p.item_hand == 0 and not p.item_front:
		z_hand_n = z_arm_n + 1

	# Назначаем Z и Joint-Aware Separation Strengths (0=шов отсутствует, 1=мягкая тень -1 LUT, 2=чёткое разделение -2 LUT)
	_set_z_limb("arm_far", z_arm_f, float(z_arm_f), float(z_arm_f), PID_ARM_FAR, 1.0)
	_set_z_limb("arm_far_dist", 63, 63.0, 63.0, PID_ARM_FAR, 1.0)
	_set_z_rigid("hand_far", z_hand_f, float(z_hand_f), PID_ARM_FAR, 1.0)
	_set_z_rigid("weapon_back", z_wpn_b, float(z_wpn_b), PID_WEAPON_BACK, 2.0)
	_set_z_limb("leg_far", z_leg_f, float(z_leg_f), float(z_leg_f), PID_LEG_FAR, 1.0)
	_set_z_rigid("boot_far", z_leg_f + 1, float(z_leg_f), PID_LEG_FAR, 0.0) # общий ID и 0 шва на лодыжке!
	_set_z_limb("coat_tail", z_tail, float(z_tail), float(z_tail), PID_COAT_TAIL, 1.0)
	_set_z_rigid("tool_bag", z_bag, float(z_bag), PID_TOOL_BAG, 1.0)
	_set_z_limb("leg_near", z_leg_n, float(z_leg_n), float(z_leg_n), PID_LEG_NEAR, 2.0)
	_set_z_rigid("boot_near", z_leg_n + 1, float(z_leg_n), PID_LEG_NEAR, 0.0) # бесшовный переход в сапог!
	_set_z_limb("torso", z_torso, float(z_torso), float(z_torso), PID_TORSO, 1.0)
	_set_z_rigid("hair_bun", z_bun, float(z_head), PID_HEAD, 0.0) # бесшовный стык пучка с затылком!
	_set_z_rigid("head", z_head, float(z_head), PID_HEAD, 2.0)
	_set_z_limb("arm_near", z_arm_n, float(z_arm_n), float(z_arm_n), PID_ARM_NEAR, 1.0)
	_set_z_limb("capelet", z_cape, float(z_cape), float(z_cape), PID_CAPELET, 1.0)
	_set_z_rigid("weapon_front", z_wpn_f, float(z_wpn_f), PID_WEAPON_FRONT, 2.0)
	_set_z_rigid("hand_near", z_hand_n, float(z_hand_n), PID_ARM_NEAR, 1.0)

	# ========================================================================== 1. ЦЕЛЬНЫЕ 2-КОСТНЫЕ РУКИ + SHOULDER GIRDLE (§10, §14)
	# На текстурах v1 требуется чуть более выраженный профиль толщины для компенсации тонкой рисовки v1;
	# на текстурах v2 профиль точнее привязан к уже скульптурной анатомии ассета!
	var arm_prof: Vector4 = Vector4(1.16, 1.08, 1.06, 1.12) if use_v1_assets else Vector4(1.00, 0.96, 0.96, 0.98)
	var arm_bend_comp: float = 0.11 if use_v1_assets else 0.06
	var arm_raise_n: float = clampf((p.arm_near.x - 45.0) / 110.0, 0.0, 1.0)
	var arm_raise_f: float = clampf((p.arm_far.x - 45.0) / 110.0, 0.0, 1.0)
	var sh_gusset_n: float = arm_raise_n * 0.18
	var sh_gusset_f: float = arm_raise_f * 0.14

	if far_forearm_in_front:
		_cfg_2bone("arm_far", "arm_far", "arm_far", sh_f, el_f, ha_f, 1.0, 0, arm_prof, arm_bend_comp, sh_gusset_f, 0.0, 2.0, 0.42, 0.65, 0.45, 7, facing_sign, 1)
		_cfg_2bone("arm_far_dist", "arm_far", "arm_far", sh_f, el_f, ha_f, 1.0, 0, arm_prof, arm_bend_comp, sh_gusset_f, 0.0, 2.0, 0.42, 0.65, 0.45, 7, facing_sign, 2)
	else:
		_set_vis("arm_far_dist", false)
		_cfg_2bone("arm_far", "arm_far", "arm_far", sh_f, el_f, ha_f, 1.0, 0, arm_prof, arm_bend_comp, sh_gusset_f, 0.0, 2.0, 0.42, 0.65, 0.45, 7, facing_sign, 0)

	_cfg_2bone("arm_near", "arm_near", "arm_near", sh_n, el_n, ha_n, 1.0, 0, arm_prof, arm_bend_comp, sh_gusset_n, 0.0, 2.1, 0.46, 0.72, 0.50, 7, facing_sign, 0)

	# Кисти-перчатки
	var fa_dir_f: Vector2 = (ha_f - el_f).normalized() if ha_f.distance_squared_to(el_f) > 0.1 else Vector2.DOWN
	var fa_rot_f: float = atan2(fa_dir_f.y, fa_dir_f.x) - PI * 0.5
	var hand_piv_arr: Array = (_rig.meta.get("hand", {}) as Dictionary).get("pivot", [3.0, 3.0]) as Array
	var hand_piv := Vector2(float(hand_piv_arr[0]), float(hand_piv_arr[1]))
	_cfg_rigid("hand_far", "hand_far", ha_f + fa_dir_f * 1.15, hand_piv, fa_rot_f, 1.0, 6, 4, 0.0)

	var fa_dir_n: Vector2 = (ha_n - el_n).normalized() if ha_n.distance_squared_to(el_n) > 0.1 else Vector2.DOWN
	var fa_rot_n: float = atan2(fa_dir_n.y, fa_dir_n.x) - PI * 0.5
	_cfg_rigid("hand_near", "hand_near", ha_n + fa_dir_n * 1.15, hand_piv, fa_rot_n, 1.0, 6, 4, 0.0)

	# ========================================================================== 2. ЦЕЛЬНЫЕ 2-КОСТНЫЕ НОГИ + АНАТОМИЧЕСКИЕ ПРОФИЛИ (§10, §15)
	var leg_prof: Vector4 = Vector4(1.16, 1.10, 1.08, 1.14) if use_v1_assets else Vector4(0.98, 0.96, 0.96, 0.98)
	var leg_bend_comp: float = 0.11 if use_v1_assets else 0.07
	var split_deg: float = absf(fposmod(p.leg_near.x - p.leg_far.x + 180.0, 360.0) - 180.0)
	var hip_gusset: float = clampf((split_deg - 28.0) / 85.0, 0.0, 1.0) * 0.12

	_cfg_2bone("leg_far", "leg_far", "leg_far", hip_f, kn_f, an_f, 1.0, 0, leg_prof, leg_bend_comp, hip_gusset, 0.0, 2.4, 0.54, 0.72, 0.45, 7, facing_sign, 0)
	_cfg_2bone("leg_near", "leg_near", "leg_near", hip_n, kn_n, an_n, 1.0, 0, leg_prof, leg_bend_comp, hip_gusset, 0.0, 2.5, 0.58, 0.78, 0.50, 7, facing_sign, 0)

	# Жёсткие сапоги через 4x4 RotSprite
	var boot_piv_arr: Array = (_rig.meta.get("boot", {}) as Dictionary).get("pivot", [4.0, 2.5]) as Array
	var boot_piv := Vector2(float(boot_piv_arr[0]), float(boot_piv_arr[1]))
	var foot_rad_f: float = deg_to_rad(float(j.get("foot_deg_f", 0.0)))
	var foot_rad_n: float = deg_to_rad(float(j.get("foot_deg_n", 0.0)))
	_cfg_rigid("boot_far", "boot_far", PFGrid.snap_vec2(an_f), boot_piv, foot_rad_f, 1.0, 7, 4, 0.0)
	_cfg_rigid("boot_near", "boot_near", PFGrid.snap_vec2(an_n), boot_piv, foot_rad_n, 1.0, 7, 4, 0.0)

	# ========================================================================== 3. ГИБКИЙ ТОРС + ЗАЩИТА ТАЛИИ + LANDMARK YAW WARP (§13-18)
	var auto_arch: float = spine_arch_px
	if absf(lean_deg) > 35.0:
		auto_arch -= clampf((absf(lean_deg) - 35.0) / 55.0, 0.0, 1.0) * 2.2
	var mid_spine: Vector2 = up_pelvis.lerp(neck, 0.50) + fw * auto_arch
	var torso_nflip: float = 1.0 if is_flipped_yaw else -1.0
	var arch_comp: float = clampf(absf(auto_arch) * 0.045, 0.0, 0.14)
	var yaw_breadth: float = 0.08 * absf(sin(deg_to_rad(yaw_norm)))
	# Защита талии и таза: никогда не превращает корпус в узкую изогнутую ленту!
	var torso_prof: Vector4 = (
		Vector4(1.14 + yaw_breadth, 1.12 + arch_comp + yaw_breadth, 1.12 + yaw_breadth, 1.05)
		if use_v1_assets
		else Vector4(1.01 + yaw_breadth, 1.01 + arch_comp + yaw_breadth, 1.01 + yaw_breadth, 1.00)
	)
	_cfg_2bone("torso", torso_view, "torso", up_pelvis, mid_spine, neck, torso_nflip, 0, torso_prof, 0.10, hip_gusset * 0.5, torso_warp, 2.0, 0.42, 0.25, 0.42, 7, facing_sign, 0)

	# Динамическая пелерина: мягко реагирует на поднятие руки, без «угловатых плеч» (§14)
	var raise_f: float = clampf((p.arm_near.x - 28.0) / 80.0, 0.0, 1.0)
	var raise_b: float = clampf((-p.arm_near.x - 15.0) / 55.0, 0.0, 1.0)
	var cape_back: Vector2 = up_pelvis - fw * (4.2 + 0.3 * raise_b) + up * (10.1 + 1.4 * raise_b)
	var cape_mid: Vector2 = up_pelvis + fw * 0.2 + up * (11.9 + 0.5 * raise_f)
	var cape_front: Vector2 = up_pelvis + fw * (4.3 + 0.3 * raise_f) + up * (10.1 + 1.6 * raise_f)
	_cfg_2bone("capelet", "capelet", "capelet", cape_back, cape_mid, cape_front, -1.0, 1, Vector4(1.04, 1.04, 1.04, 1.04), 0.06, 0.0, 0.0, 1.5, 0.28, 0.0, 0.40, 7, facing_sign, 0)

	# 4-точечная задняя пола плаща
	var coat_pts: PackedVector2Array = sk.get_coat_points_canvas()
	var snapped_coat := PackedVector2Array()
	for cp in coat_pts:
		snapped_coat.append(cp + snap_d)
	_cfg_4chain("coat_tail", "coat_tail", "coat_tail", snapped_coat, 1.15, 1.24, facing_sign)

	# Поясная сумка
	var bag_pos: Vector2 = up_pelvis - fw * 4.5 - up * 0.1 + bag_lag
	var bag_piv_arr: Array = (_rig.meta.get("tool_bag", {}) as Dictionary).get("pivot", [3.5, 1.0]) as Array
	var bag_piv := Vector2(float(bag_piv_arr[0]), float(bag_piv_arr[1]))
	var bag_rot: float = deg_to_rad(clampf(lean_deg * 0.35 + p.cloth_flare * 7.5, -55.0, 55.0))
	_cfg_rigid("tool_bag", "tool_bag", bag_pos, bag_piv, bag_rot, 1.0, 7, 4, 0.0)

	# ========================================================================== 4. ГОЛОВА + ПЛОТНО ПОСАЖЕННЫЙ ПУЧОК ВОЛОС (§19, §26)
	var rel_head_deg: float = lean_deg - float(j["head_deg"])
	var head_view: String = "head_fwd"
	var head_rot_rad: float = 0.0
	var head_flip_x: float = -1.0 if is_flipped_yaw else 1.0

	var head_is_back: bool = yaw_norm <= -28.0 and not is_flipped_yaw
	var head_is_front: bool = yaw_norm >= 28.0 and not is_flipped_yaw

	if head_is_back:
		head_view = "head_back34"
		if absf(rel_head_deg) > 26.0:
			head_rot_rad = deg_to_rad(rel_head_deg * 0.85)
	elif head_is_front:
		head_view = "head_front34"
		if absf(rel_head_deg) > 26.0:
			head_rot_rad = deg_to_rad(rel_head_deg * 0.85)
	else:
		if absf(rel_head_deg) <= 28.0:
			# Детерминированный выбор ракурса головы без дрожания
			if rel_head_deg > 21.0:
				head_view = "head_down"
			elif rel_head_deg < -18.0:
				head_view = "head_up"
			else:
				head_view = "head_fwd"
			head_rot_rad = 0.0
		else:
			head_view = "head_down" if (rel_head_deg > 28.0 and rel_head_deg < 75.0) else "head_fwd"
			var base_off: float = 20.0 if head_view == "head_down" else 0.0
			head_rot_rad = deg_to_rad(rel_head_deg - base_off)

	var hpivs: Dictionary = _rig.meta.get("head_pivots", {}) as Dictionary
	var hkey_short: String = head_view.substr(5)
	var hp_arr: Array = hpivs.get(hkey_short, [8.0, 12.0]) as Array
	var head_piv := Vector2(float(hp_arr[0]), float(hp_arr[1]))
	var head_anchor: Vector2 = PFGrid.snap_vec2(neck) if absf(head_rot_rad) < 0.002 else neck
	_cfg_rigid("head", head_view, head_anchor, head_piv, head_rot_rad, head_flip_x, 7, 4, 1.0)

	# Исправление дефекта v1: пучок плотно примыкает к затылку (0px разрыва!) и читается в силуэте как у Миры А!
	var hlag: Vector2 = j.get("hair_lag", Vector2.ZERO) as Vector2
	var clamped_lag := Vector2(clampf(hlag.x * 0.42, -1.0, 1.0), clampf(hlag.y * 0.42, -0.9, 0.9))
	var bun_local_off := Vector2(-5.15 * head_flip_x, -6.9)
	if head_is_back:
		bun_local_off = Vector2(-1.7, -6.9)
	elif head_is_front:
		bun_local_off = Vector2(-4.7, -7.2)
	var bun_pos: Vector2 = head_anchor + bun_local_off.rotated(head_rot_rad) + Vector2(-clamped_lag.x, clamped_lag.y)
	var bun_piv_arr: Array = (_rig.meta.get("hair_bun", {}) as Dictionary).get("pivot", [3.5, 3.0]) as Array
	var bun_piv := Vector2(float(bun_piv_arr[0]), float(bun_piv_arr[1]))
	_cfg_rigid("hair_bun", "hair_bun", bun_pos, bun_piv, head_rot_rad, head_flip_x, 7, 4, 0.0)

	# ========================================================================== 5. ЖЁСТКИЙ ЛАТУННЫЙ КАМЕРТОН (4x4 RotSprite + 1px Prong Lock!)
	if p.item_hand == 3:
		_set_vis("weapon_front", false)
		_set_vis("weapon_back", false)
	else:
		var w_anchor: Vector2 = (j["item_anchor"] as Vector2) + snap_d
		var w_deg: float = float(j["item_angle_deg"])
		var w_rot: float = deg_to_rad(-w_deg)
		var tf_meta: Dictionary = _rig.meta.get("tuning_fork", {}) as Dictionary
		var butt_y: float = float(tf_meta.get("butt_y", 2.0))
		var tip_y: float = float(tf_meta.get("tip_y", 25.0))
		var cx_tf: float = float((tf_meta.get("pivot", [5.0, 5.5]) as Array)[0])
		var grip_y: float = lerpf(butt_y, tip_y, clampf(p.item_grip, 0.0, 1.0))
		var tf_piv := Vector2(cx_tf, grip_y)
		# На v1-вилке (толстые 2px зубцы) порог 8/16 держит форму стройной; на v2-вилке (тонкие 1px зубцы + маска) thin_thr=4 хранит непрерывность 1px зубцов!
		var w_thr: int = 8 if use_v1_assets else 7
		var w_thin_thr: int = 6 if use_v1_assets else 4
		if p.item_front:
			_set_vis("weapon_back", false)
			_cfg_rigid("weapon_front", "tuning_fork", w_anchor, tf_piv, w_rot, 1.0, w_thr, w_thin_thr, 0.0)
		else:
			_set_vis("weapon_front", false)
			_cfg_rigid("weapon_back", "tuning_fork", w_anchor, tf_piv, w_rot, 1.0, w_thr, w_thin_thr, 0.0)

	if _color_vp != null:
		_color_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _id_vp != null:
		_id_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	diag_last_update_usec = Time.get_ticks_usec() - t0
	diag_total_updates += 1
