@tool
class_name PFExpPixelSkin2DV3
extends Node2D
## Experimental Pixel Skinning Renderer v3 — Multi-View Artistic Skinning (Mira C in v3 Lab).
##
## Построен поверх проверенного пайплайна v2 (корректирующая деформация 4x4, композитный шейдер
## `pf_exp_composite_v2.gdshader` с потерь-устойчивым A=1.0 ID-буфером) и расширяет его до полноценного
## многовидового художественного рендеринга (§§23–40):
##   1) Полная 360° система углов атласа (0=Front, 45=FR, 90=Right Profile, 135=BR, 180=Back, 225=BL, 270=Left, 315=FL)
##      с явным преобразованием `atlas_yaw = fposmod(90.0 - body_yaw_deg, 360.0)` (§7).
##   2) Независимый слой визуальных ориентаций (Visual Pose Layer, §§24–27):
##      плечи (`body_yaw`), таз/юбка (`pelvis_yaw_offset`), голова (`head_yaw_offset` + `head_pitch`),
##      руки, ноги, кисти, сапоги и камертон управляются независимо БЕЗ изменения логических костей скелета!
##   3) Три переключаемых режима промежуточной реконструкции (§29, §43, §66):
##      0 = Nearest View Selection | 1 = Single View Warp | 2 = Landmark-Based Multi-View Reconstruction!
##   4) Управляемое перспективное укорочение конечностей и оружия (Foreshortening, §§34–37) с выбором
##      специальных ракурсов (`toward_cam`, `away_cam`, `edge_on`, `sole_kick`, `open_palm`).
##   5) Истинная 360° цилиндрическая глубина (View-Aware + Segment-Aware Occlusion, §§38–39):
##      левая рука (резонатор), правая рука (крага + камертон), поясная сумка на левом-заднем бедре
##      (`phi = -128°`), плащ и пучок волос корректно обходят корпус при полном обороте 360°!

const LIMB_SHADER_V3 := "res://experiments/pixel_skinning/renderer_v3/pf_exp_limb_skin_v3.gdshader"
const RIGID_SHADER_V3 := "res://experiments/pixel_skinning/renderer_v3/pf_exp_rigid_multiview_v3.gdshader"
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

const ANGLES_8: Array[int] = [0, 45, 90, 135, 180, 225, 270, 315]

@export var skeleton_path: NodePath = NodePath("")
@export var canvas_size: Vector2i = Vector2i(112, 104)
@export var origin_px: Vector2 = Vector2(56.0, 94.0)
@export var manual_pipeline_mode: bool = true

# --- Visual Orientation Layer (§§24–27): никогда не изменяет логические кости PFPixelSkeleton2D! ---
@export var body_yaw_deg: float = 0.0            # Legacy-совместимость (0° = Right Profile -> atlas 90°)
@export var use_atlas_yaw_direct: bool = false   # Если true — напрямую читает atlas_yaw_deg (0..360°)
@export var atlas_yaw_deg: float = 90.0
@export var pelvis_yaw_offset_deg: float = 0.0   # Независимый разворот таза/юбки относительно плеч!
@export var head_yaw_offset_deg: float = 0.0     # Независимый поворот головы!
@export var head_pitch_deg: float = 0.0          # Наклон головы вверх (-) / вниз (+)
@export var spine_arch_px: float = 0.0
@export var bag_lag: Vector2 = Vector2.ZERO

@export var arm_near_yaw_offset_deg: float = 0.0
@export var arm_near_foreshorten: float = 0.0    # 0=плоско, +1=сильно на зрителя, -1=от зрителя
@export var arm_far_yaw_offset_deg: float = 0.0
@export var arm_far_foreshorten: float = 0.0

@export var leg_near_yaw_offset_deg: float = 0.0
@export var leg_near_foreshorten: float = 0.0
@export var leg_far_yaw_offset_deg: float = 0.0
@export var leg_far_foreshorten: float = 0.0

@export var weapon_yaw_deg: float = 0.0          # 0=flat_broad, 45=angle_34, 90=edge_on
@export var weapon_foreshorten: float = 0.0      # +1=toward_cam, -1=away_cam
@export var hand_near_override: String = ""
@export var hand_far_override: String = ""
@export var boot_near_override: String = ""

# --- Режимы алгоритма и честной диагностики (§29, §43, §58) ---
@export_enum("Nearest View", "Single View Warp", "Landmark Multi-View") var reconstruction_mode: int = 2
@export var enable_relight: bool = true
@export var enable_inner_sep: bool = true
@export var enable_rim: bool = true
@export var deformation_only: bool = false

var _skeleton: PFPixelSkeleton2D = null
var _rig: PFExpMultiViewRigV3 = null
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
	_rig = PFExpMultiViewRigV3.get_or_load()
	_limb_shader = ResourceLoader.load(LIMB_SHADER_V3) as Shader
	_rigid_shader = ResourceLoader.load(RIGID_SHADER_V3) as Shader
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


func get_rig() -> PFExpMultiViewRigV3:
	return _rig


func get_color_viewport() -> SubViewport:
	return _color_vp


func get_id_viewport() -> SubViewport:
	return _id_vp


func reset_visual_orientations() -> void:
	body_yaw_deg = 0.0
	use_atlas_yaw_direct = false
	atlas_yaw_deg = 90.0
	pelvis_yaw_offset_deg = 0.0
	head_yaw_offset_deg = 0.0
	head_pitch_deg = 0.0
	spine_arch_px = 0.0
	arm_near_yaw_offset_deg = 0.0
	arm_near_foreshorten = 0.0
	arm_far_yaw_offset_deg = 0.0
	arm_far_foreshorten = 0.0
	leg_near_yaw_offset_deg = 0.0
	leg_near_foreshorten = 0.0
	leg_far_yaw_offset_deg = 0.0
	leg_far_foreshorten = 0.0
	weapon_yaw_deg = 0.0
	weapon_foreshorten = 0.0
	hand_near_override = ""
	hand_far_override = ""
	boot_near_override = ""


func _ensure_pipeline() -> void:
	if _color_vp == null:
		_color_vp = _make_subviewport("_ExpV3ColorVP")
		add_child(_color_vp)
	if _id_vp == null:
		_id_vp = _make_subviewport("_ExpV3IdVP")
		add_child(_id_vp)

	if _layers.is_empty():
		var defs: Array[Array] = [
			["arm_far", "limb"],
			["arm_far_dist", "limb"],
			["hand_far", "rigid"],
			["weapon_back", "rigid"],
			["leg_far", "limb"],
			["boot_far", "rigid"],
			["coat_tail", "limb"],
			["tool_bag", "rigid"],
			["leg_near", "limb"],
			["boot_near", "rigid"],
			["torso", "limb"],
			["pelvis", "limb"],       # Независимый слой таза + разрезная V-юбка плаща!
			["hair_bun", "rigid"],
			["head", "rigid"],
			["arm_near", "limb"],
			["arm_near_dist", "limb"],
			["capelet", "limb"],
			["weapon_front", "rigid"],
			["hand_near", "rigid"],
		]
		for d in defs:
			_create_layer(String(d[0]), String(d[1]))

	if _out_sprite == null:
		_out_sprite = Sprite2D.new()
		_out_sprite.name = "_ExpV3SkinOutput"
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


func _set_dual_tex(slot: String, part_a: String, part_b: String, view_t: float, lm_a: Vector4, lm_b: Vector4) -> void:
	var ta: ImageTexture = _rig.get_tex(part_a)
	var ma: ImageTexture = _rig.get_mask_tex(part_a)
	var tb: ImageTexture = _rig.get_tex(part_b) if part_b != "" else ta
	var mb: ImageTexture = _rig.get_mask_tex(part_b) if part_b != "" else ma
	var sz: Vector2 = _rig.get_size_1x(part_a)
	_set_both(slot, "u_part_tex", ta)
	_set_both(slot, "u_part_tex_b", tb)
	_set_both(slot, "u_src_size_1x", sz)
	_set_both(slot, "u_has_feature_mask", 1 if ma != null else 0)
	if ma != null:
		_set_both(slot, "u_feature_mask_tex", ma)
	_set_both(slot, "u_has_feature_mask_b", 1 if mb != null else 0)
	if mb != null:
		_set_both(slot, "u_feature_mask_tex_b", mb)
	_set_both(slot, "u_recon_mode", reconstruction_mode)
	_set_both(slot, "u_view_t", view_t)
	_set_both(slot, "u_lm_a", lm_a)
	_set_both(slot, "u_lm_b", lm_b)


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


## Находит пару соседних 45°-ракурсов (ang_a, ang_b) и непрерывный t in [0..1] с точным переходом 359° -> 0° (§33)!
static func _bracket_8(angle_deg: float) -> Dictionary:
	var a: float = fposmod(angle_deg, 360.0)
	var sector: int = int(floorf(a / 45.0)) % 8
	var next_s: int = (sector + 1) % 8
	var t: float = (a - float(sector) * 45.0) / 45.0
	return {
		"a": sector * 45,
		"b": next_s * 45,
		"ka": "%03d" % (sector * 45),
		"kb": "%03d" % (next_s * 45),
		"t": clampf(t, 0.0, 1.0),
	}


static func _pick_limb_view_pair(yaw_deg: float, foreshorten: float) -> Dictionary:
	if foreshorten >= 0.42:
		return {"va": "toward_cam", "vb": "toward_cam", "t": 0.0}
	var a: float = fposmod(yaw_deg, 360.0)
	# Сворачиваем 0..360 к 0..180 симметрично (0=front, 45=f34, 90=side, 135=b34, 180=back)
	var sym: float = a if a <= 180.0 else (360.0 - a)
	var names: Array[String] = ["000_front", "045_f34", "090_side", "135_b34", "180_back"]
	var idx: int = clampi(int(floorf(sym / 45.0)), 0, 3)
	var t: float = clampf((sym - float(idx) * 45.0) / 45.0, 0.0, 1.0)
	return {"va": names[idx], "vb": names[idx + 1], "t": t}


static func _pick_boot_view(yaw_deg: float, override_v: String = "") -> Dictionary:
	if override_v != "":
		return {"va": override_v, "vb": override_v, "t": 0.0, "piv": Vector2(5.0, 3.0)}
	var br: Dictionary = _bracket_8(yaw_deg)
	var map8: Dictionary = {
		0: ["000_front", Vector2(6.0, 3.0)],
		45: ["045_f34", Vector2(5.0, 3.0)],
		90: ["090_side_r", Vector2(5.0, 3.0)],
		135: ["135_b34", Vector2(5.0, 3.0)],
		180: ["180_back", Vector2(6.0, 3.0)],
		225: ["225_b34_l", Vector2(8.0, 3.0)],
		270: ["270_side_l", Vector2(8.0, 3.0)],
		315: ["315_f34_l", Vector2(8.0, 3.0)],
	}
	var ia: int = int(br["a"])
	var ib: int = int(br["b"])
	var t: float = float(br["t"])
	var pick_i: int = ib if t >= 0.5 else ia
	var sp: Array = map8[pick_i] as Array
	return {"va": String(sp[0]), "vb": String(sp[0]), "t": 0.0, "piv": sp[1] as Vector2}


static func _pick_hand_view(yaw_deg: float, foreshorten: float, override_v: String = "") -> String:
	if override_v != "":
		return override_v
	if foreshorten >= 0.40:
		return "toward_cam"
	var a: float = fposmod(yaw_deg, 360.0)
	var sym: float = a if a <= 180.0 else (360.0 - a)
	if sym < 25.0:
		return "front_knuckles"
	elif sym < 65.0:
		return "three_quarter"
	elif sym < 115.0:
		return "side_grip"
	return "back_hand"


static func _pick_coat_tail_view(yaw_deg: float) -> Dictionary:
	var a: float = fposmod(yaw_deg, 360.0)
	var sym: float = a if a <= 180.0 else (360.0 - a)
	var names: Array[String] = ["000_split_rear", "045_f34", "090_side", "135_b34", "180_full_vent"]
	var idx: int = clampi(int(floorf(sym / 45.0)), 0, 3)
	var t: float = clampf((sym - float(idx) * 45.0) / 45.0, 0.0, 1.0)
	return {"va": names[idx], "vb": names[idx + 1], "t": t}


static func _pick_bag_view(yaw_deg: float) -> String:
	var a: float = fposmod(yaw_deg, 360.0)
	if a < 28.0 or a > 332.0:
		return "000_edge"
	elif a < 70.0 or a > 290.0:
		return "045_front_edge"
	elif a < 115.0:
		return "090_side"
	elif a < 155.0 or a > 245.0:
		return "135_angled"
	return "180_full_clasp"


static func _pick_weapon_view(wyaw_deg: float, w_fore: float) -> String:
	if w_fore >= 0.42:
		return "toward_cam"
	if w_fore <= -0.42:
		return "away_cam"
	var w_abs: float = absf(fposmod(wyaw_deg + 90.0, 180.0) - 90.0)
	if w_abs >= 68.0:
		return "edge_on"
	elif w_abs >= 30.0:
		return "angle_34"
	return "flat_broad"


func _cfg_2bone(
	slot: String,
	part_a: String,
	part_b: String,
	view_t: float,
	lm_a: Vector4,
	lm_b: Vector4,
	anchor_key: String,
	p0: Vector2,
	p1: Vector2,
	p2: Vector2,
	normal_flip: float,
	swap_uv: int,
	w_prof: Vector4,
	bend_comp: float,
	root_gusset: float,
	yaw_warp: float,
	fore_w: float,
	joint_round: float,
	outer_bulge: float,
	crease_str: float,
	relight_str: float,
	alpha_thr: int,
	facing_sign: float,
	seg_mask: int = 0
) -> void:
	_set_vis(slot, true)
	_set_dual_tex(slot, part_a, part_b, view_t, lm_a, lm_b)
	var m: Dictionary = _rig.get_anchor(anchor_key)
	var eff_relight: float = 0.0 if (deformation_only or not enable_relight) else relight_str
	_set_both(slot, "u_mode", 0)
	_set_both(slot, "u_seg_mask", seg_mask)
	_set_both(slot, "u_p0", p0)
	_set_both(slot, "u_p1", p1)
	_set_both(slot, "u_p2", p2)
	_set_both(slot, "u_tex_u_start", float(m.get("u_start", 2.0)))
	_set_both(slot, "u_tex_u_joint", float(m.get("u_joint", 10.0)))
	_set_both(slot, "u_tex_u_end", float(m.get("u_end", 18.0)))
	_set_both(slot, "u_tex_v_center", float(m.get("v_center", 6.5)))
	_set_both(slot, "u_pad_start", float(m.get("pad_start", 1.6)))
	_set_both(slot, "u_pad_end", float(m.get("pad_end", 1.6)))
	_set_both(slot, "u_normal_flip", normal_flip)
	_set_both(slot, "u_swap_uv", swap_uv)
	_set_both(slot, "u_width_profile", w_prof)
	_set_both(slot, "u_bend_thickness_comp", bend_comp)
	_set_both(slot, "u_root_gusset", root_gusset)
	_set_both(slot, "u_yaw_warp_px", yaw_warp)
	_set_both(slot, "u_foreshorten_w", fore_w)
	_set_both(slot, "u_joint_roundness", joint_round)
	_set_both(slot, "u_outer_cap_bulge", outer_bulge)
	_set_both(slot, "u_crease_strength", 0.0 if deformation_only else crease_str)
	_set_both(slot, "u_relight_strength", eff_relight)
	_set_both(slot, "u_alpha_threshold", alpha_thr)
	_set_both(slot, "u_facing_sign", facing_sign)
	var max_w: float = maxf(maxf(w_prof.x, w_prof.y), maxf(w_prof.z, w_prof.w)) * fore_w + bend_comp + root_gusset
	var margin: float = maxf(10.0, max_w * 8.5 + maxf(float(m.get("pad_start", 2.0)), float(m.get("pad_end", 2.0))))
	_set_both(slot, "u_bbox", _bbox_pts([p0, p1, p2], margin, canvas_size))


func _cfg_4chain(slot: String, part_a: String, part_b: String, view_t: float, pts: PackedVector2Array, w_top: float, w_bot: float, facing_sign: float) -> void:
	if pts.size() < 4:
		_set_vis(slot, false)
		return
	_set_vis(slot, true)
	_set_dual_tex(slot, part_a, part_b, view_t, Vector4(-4.5, 0.0, 4.5, 0.0), Vector4(-4.5, 0.0, 4.5, 0.0))
	var m: Dictionary = _rig.get_anchor("coat_tail")
	var eff_relight: float = 0.0 if (deformation_only or not enable_relight) else 0.40
	_set_both(slot, "u_mode", 1)
	_set_both(slot, "u_seg_mask", 0)
	_set_both(slot, "u_p0", pts[0])
	_set_both(slot, "u_p1", pts[1])
	_set_both(slot, "u_p2", pts[2])
	_set_both(slot, "u_p3", pts[3])
	_set_both(slot, "u_tex_u_start", float(m.get("u_start", 1.5)))
	_set_both(slot, "u_tex_u_end", float(m.get("u_end", 17.5)))
	_set_both(slot, "u_tex_v_center", float(m.get("v_center", 7.5)))
	_set_both(slot, "u_pad_start", float(m.get("pad_start", 1.0)))
	_set_both(slot, "u_pad_end", float(m.get("pad_end", 1.5)))
	_set_both(slot, "u_normal_flip", 1.0)
	_set_both(slot, "u_swap_uv", 0)
	_set_both(slot, "u_width_profile", Vector4(w_top, w_top, w_bot, w_bot))
	_set_both(slot, "u_foreshorten_w", 1.0)
	_set_both(slot, "u_relight_strength", eff_relight)
	_set_both(slot, "u_alpha_threshold", 7)
	_set_both(slot, "u_facing_sign", facing_sign)
	_set_both(slot, "u_bbox", _bbox_pts([pts[0], pts[1], pts[2], pts[3]], 10.0, canvas_size))


func _cfg_rigid(
	slot: String,
	part_a: String,
	part_b: String,
	view_t: float,
	lm_a: Vector4,
	lm_b: Vector4,
	pos: Vector2,
	pivot: Vector2,
	rot_rad: float,
	flip_x: float = 1.0,
	axis_scale: Vector2 = Vector2.ONE,
	single_warp_px: float = 0.0,
	alpha_thr: int = 7,
	thin_thr: int = 4,
	preserve_eye: float = 0.0
) -> void:
	_set_vis(slot, true)
	_set_dual_tex(slot, part_a, part_b, view_t, lm_a, lm_b)
	var sz: Vector2 = _rig.get_size_1x(part_a)
	_set_both(slot, "u_pos", pos)
	_set_both(slot, "u_pivot", pivot)
	_set_both(slot, "u_rot_rad", rot_rad)
	_set_both(slot, "u_flip_x", flip_x)
	_set_both(slot, "u_axis_scale", axis_scale)
	_set_both(slot, "u_single_warp_px", single_warp_px)
	_set_both(slot, "u_alpha_threshold", alpha_thr)
	_set_both(slot, "u_thin_alpha_threshold", thin_thr)
	_set_both(slot, "u_preserve_dark_eye", preserve_eye)
	var r: float = maxf(sz.x * axis_scale.x, sz.y * axis_scale.y) + 3.0
	_set_both(slot, "u_bbox", _bbox_pts([pos], r, canvas_size))


func _torso_lm_vec(view_key: String) -> Vector4:
	var d: Dictionary = _rig.get_landmarks("torsos", view_key)
	var vis: float = float(d.get("front_visible", 0.0))
	var fx: float = float(d.get("front_trim_x", 0.0)) if vis > 0.5 else float(d.get("back_seam_x", 0.0))
	return Vector4(float(d.get("left_edge", -4.5)), fx, float(d.get("right_edge", 4.5)), vis)


func _pelvis_lm_vec(view_key: String) -> Vector4:
	var d: Dictionary = _rig.get_landmarks("pelvis", view_key)
	return Vector4(float(d.get("left_edge", -4.5)), float(d.get("buckle_x", 0.0)), float(d.get("right_edge", 4.5)), float(d.get("buckle_vis", 0.0)))


func _head_lm_vec(view_key: String) -> Vector4:
	var d: Dictionary = _rig.get_landmarks("heads", view_key)
	return Vector4(2.5, float(d.get("nose_x", 9.0)), 15.5, float(d.get("face_vis", 0.0)))


## Применяет чисто ВИЗУАЛЬНОЕ перспективное укорочение конечности (не меняет логические кости скелета §25!).
static func _apply_visual_foreshorten(root: Vector2, mid: Vector2, tip: Vector2, fore: float) -> Array[Vector2]:
	var f_abs: float = clampf(absf(fore), 0.0, 1.0)
	if f_abs < 0.01:
		return [root, mid, tip]
	var scale_len: float = 1.0 - 0.34 * f_abs
	var v1: Vector2 = (mid - root) * scale_len
	var v2: Vector2 = (tip - mid) * (1.0 - 0.38 * f_abs)
	var m_new: Vector2 = root + v1
	var t_new: Vector2 = m_new + v2
	return [root, m_new, t_new]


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

	# 1. Единая 360° система углов (§7): legacy body_yaw=0 (Right Profile) <-> atlas_yaw=90°!
	var torso_atlas_yaw: float = fposmod(atlas_yaw_deg if use_atlas_yaw_direct else (90.0 - body_yaw_deg), 360.0)
	var pelvis_atlas_yaw: float = fposmod(torso_atlas_yaw + pelvis_yaw_offset_deg, 360.0)
	var head_atlas_yaw: float = fposmod(torso_atlas_yaw + head_yaw_offset_deg, 360.0)
	var arm_r_yaw: float = fposmod(torso_atlas_yaw + arm_near_yaw_offset_deg, 360.0)
	var arm_l_yaw: float = fposmod(torso_atlas_yaw + arm_far_yaw_offset_deg, 360.0)
	var leg_r_yaw: float = fposmod(pelvis_atlas_yaw + leg_near_yaw_offset_deg, 360.0)
	var leg_l_yaw: float = fposmod(pelvis_atlas_yaw + leg_far_yaw_offset_deg, 360.0)

	var th_t: float = deg_to_rad(torso_atlas_yaw)
	var th_p: float = deg_to_rad(pelvis_atlas_yaw)
	var broad_t: float = absf(cos(th_t)) # 0 на 90°/270° профиле, 1 на 0°/180° анфас/спина
	var broad_p: float = absf(cos(th_p))

	var raw_up_pelvis: Vector2 = j["upper_pelvis"] as Vector2
	var snap_d: Vector2 = PFGrid.snap_vec2(raw_up_pelvis) - raw_up_pelvis

	var up_pelvis: Vector2 = raw_up_pelvis + snap_d
	var neck: Vector2 = (j["neck"] as Vector2) + snap_d
	var fw: Vector2 = j["fw"] as Vector2
	var up: Vector2 = j["up"] as Vector2
	var lean_deg: float = float(j["lean_deg"])

	# Базовые логические суставы скелета (НЕ изменяем логический скелет — делаем чисто визуальную 3D-проекцию плеч/бёдер!)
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

	# 3D цилиндрическое разведение правого (+90°) и левого (-90°) плеча/бедра при повороте к 0° Front / 180° Back!
	# На 90° профиле sin(90-90)=0 -> 0px смещения (100% совпадение со штатным 2D-скелетом!)
	var sh_r_proj_x: float = 4.6 * sin(th_t - PI * 0.5) # -4.6 на Front(0°), 0 на Right(90°), +4.6 на Back(180°)
	var sh_l_proj_x: float = 4.6 * sin(th_t + PI * 0.5)
	var hip_r_proj_x: float = 2.6 * sin(th_p - PI * 0.5)
	var hip_l_proj_x: float = 2.6 * sin(th_p + PI * 0.5)

	var d_sh_n := Vector2(sh_r_proj_x, 0.0)
	var d_sh_f := Vector2(sh_l_proj_x, 0.0)
	var d_hip_n := Vector2(hip_r_proj_x, 0.0)
	var d_hip_f := Vector2(hip_l_proj_x, 0.0)

	sh_n += d_sh_n; el_n += d_sh_n; ha_n += d_sh_n
	sh_f += d_sh_f; el_f += d_sh_f; ha_f += d_sh_f
	hip_n += d_hip_n; kn_n += d_hip_n; an_n += d_hip_n
	hip_f += d_hip_f; kn_f += d_hip_f; an_f += d_hip_f

	# Перспективное укорочение конечностей (Visual Projection Layer, §§34–36)
	var an_pts: Array[Vector2] = _apply_visual_foreshorten(sh_n, el_n, ha_n, arm_near_foreshorten)
	sh_n = an_pts[0]; el_n = an_pts[1]; ha_n = an_pts[2]
	var af_pts: Array[Vector2] = _apply_visual_foreshorten(sh_f, el_f, ha_f, arm_far_foreshorten)
	sh_f = af_pts[0]; el_f = af_pts[1]; ha_f = af_pts[2]
	var ln_pts: Array[Vector2] = _apply_visual_foreshorten(hip_n, kn_n, an_n, leg_near_foreshorten)
	hip_n = ln_pts[0]; kn_n = ln_pts[1]; an_n = ln_pts[2]
	var lf_pts: Array[Vector2] = _apply_visual_foreshorten(hip_f, kn_f, an_f, leg_far_foreshorten)
	hip_f = lf_pts[0]; kn_f = lf_pts[1]; an_f = lf_pts[2]

	# ========================================================================== 2. VIEW-AWARE 360° DEPTH & OCCLUSION (§§38–39)
	# Истинные 3D-глубины z = cos(theta - phi) для всех частей тела!
	var z_sh_r: float = cos(th_t - PI * 0.5)   # +1 на 90° Right, -1 на 270° Left
	var z_sh_l: float = cos(th_t + PI * 0.5)   # -1 на 90° Right, +1 на 270° Left
	var z_hip_r: float = cos(th_p - PI * 0.5)
	var z_hip_l: float = cos(th_p + PI * 0.5)
	var z_back_t: float = cos(th_t - PI)       # +1 на 180° Back, -1 на 0° Front
	var z_back_p: float = cos(th_p - PI)
	var z_bag_3d: float = cos(th_p - deg_to_rad(-128.0)) # левое-заднее бедро!

	var z_torso: int = 46
	var z_pelvis: int = (55 if z_back_p > 0.25 else 48)
	var z_cape: int = 62
	var z_head: int = 56
	var z_bun: int = 56 + (3 if cos(deg_to_rad(head_atlas_yaw) - PI) > 0.15 else -4)

	var z_arm_n: int = (68 if (z_sh_r >= -0.15 or arm_near_foreshorten > 0.25) else 16)
	var z_arm_f: int = (66 if (z_sh_l > 0.15 or arm_far_foreshorten > 0.25) else 12)
	var z_leg_n: int = (38 if (z_hip_r >= -0.15 or leg_near_foreshorten > 0.25) else 22)
	var z_leg_f: int = (36 if (z_hip_l > 0.15 or leg_far_foreshorten > 0.25) else 20)
	var z_tail: int = (53 if z_back_p > 0.25 else 26)
	var z_bag: int = (60 if z_bag_3d > 0.10 else 28)

	# Высокий удар ногой или сильный вынос ноги к зрителю проходит поверх юбки!
	var norm_leg_n: float = fposmod(p.leg_near.x + 180.0, 360.0) - 180.0
	if (norm_leg_n > 68.0 and absf(lean_deg) < 65.0 and z_back_p < 0.35) or leg_near_foreshorten > 0.35:
		z_leg_n = 52
	if leg_far_foreshorten > 0.35:
		z_leg_f = 51

	# В перекате голова остаётся читаемой поверх пелерины; при поднятой руке пелерина опускается под руку
	var arm_n_raised: float = clampf((p.arm_near.x - 42.0) / 85.0, 0.0, 1.0)
	if arm_n_raised > 0.55 and z_back_t < 0.25:
		z_cape = 58
	if absf(lean_deg) > 70.0 and z_back_t < 0.35:
		z_head = 76
		z_bun = 74

	# Part-Local Segment Occlusion для дальней и ближней руки (§39)
	var far_forearm_front: bool = (z_arm_f < z_torso) and (p.arm_far.x > 64.0 and (ha_f.x - up_pelvis.x) > 5.0 and absf(lean_deg) < 70.0)
	var near_forearm_front: bool = (z_arm_n < z_torso) and (arm_near_foreshorten > 0.15)

	var wpn_in_front: bool = p.item_front and (z_arm_n > z_torso or weapon_foreshorten > 0.20)
	var z_wpn_f: int = 84
	var z_wpn_b: int = 18
	var z_hand_n: int = (88 if wpn_in_front else (z_arm_n + 2))
	var z_hand_f: int = (65 if far_forearm_front else (z_arm_f + 2))
	if p.item_hand == 0 and not wpn_in_front:
		z_hand_n = z_arm_n + 1

	_set_z_limb("arm_far", z_arm_f, float(z_arm_f), float(z_arm_f), PID_ARM_FAR, 1.0)
	_set_z_limb("arm_far_dist", 64, 64.0, 64.0, PID_ARM_FAR, 1.0)
	_set_z_rigid("hand_far", z_hand_f, float(z_hand_f), PID_ARM_FAR, 1.0)
	_set_z_rigid("weapon_back", z_wpn_b, float(z_wpn_b), PID_WEAPON_BACK, 2.0)
	_set_z_limb("leg_far", z_leg_f, float(z_leg_f), float(z_leg_f), PID_LEG_FAR, 1.0)
	_set_z_rigid("boot_far", z_leg_f + 1, float(z_leg_f), PID_LEG_FAR, 0.0)
	_set_z_limb("coat_tail", z_tail, float(z_tail), float(z_tail), PID_COAT_TAIL, 1.0)
	_set_z_rigid("tool_bag", z_bag, float(z_bag), PID_TOOL_BAG, 1.0)
	_set_z_limb("leg_near", z_leg_n, float(z_leg_n), float(z_leg_n), PID_LEG_NEAR, 2.0)
	_set_z_rigid("boot_near", z_leg_n + 1, float(z_leg_n), PID_LEG_NEAR, 0.0)
	_set_z_limb("torso", z_torso, float(z_torso), float(z_torso), PID_TORSO, 1.0)
	_set_z_limb("pelvis", z_pelvis, float(z_pelvis), float(z_pelvis), PID_TORSO, 0.0) # бесшовный пояс на стыке с торсом!
	_set_z_rigid("hair_bun", z_bun, float(z_head), PID_HEAD, 0.0)
	_set_z_rigid("head", z_head, float(z_head), PID_HEAD, 2.0)
	_set_z_limb("arm_near", z_arm_n, float(z_arm_n), float(z_arm_n), PID_ARM_NEAR, 1.0)
	_set_z_limb("arm_near_dist", 70, 70.0, 70.0, PID_ARM_NEAR, 1.0)
	_set_z_limb("capelet", z_cape, float(z_cape), float(z_cape), PID_CAPELET, 1.0)
	_set_z_rigid("weapon_front", z_wpn_f, float(z_wpn_f), PID_WEAPON_FRONT, 2.0)
	_set_z_rigid("hand_near", z_hand_n, float(z_hand_n), PID_ARM_NEAR, 1.0)

	# ========================================================================== 3. МНОГОВИДОВЫЕ РУКИ + КИСТИ
	var arm_prof := Vector4(1.00, 0.96, 0.96, 0.98)
	var sh_g_n: float = clampf((p.arm_near.x - 45.0) / 110.0, 0.0, 1.0) * 0.16
	var sh_g_f: float = clampf((p.arm_far.x - 45.0) / 110.0, 0.0, 1.0) * 0.14
	var af_vp: Dictionary = _pick_limb_view_pair(arm_l_yaw, arm_far_foreshorten)
	var an_vp: Dictionary = _pick_limb_view_pair(arm_r_yaw, arm_near_foreshorten)
	var lm_arm := Vector4(-2.5, 0.0, 2.5, 0.0)
	var fw_far: float = 1.0 + clampf(arm_far_foreshorten, 0.0, 1.0) * 0.16
	var fw_near: float = 1.0 + clampf(arm_near_foreshorten, 0.0, 1.0) * 0.18

	var af_a: String = "arm_left_" + String(af_vp["va"])
	var af_b: String = "arm_left_" + String(af_vp["vb"])
	var af_t: float = float(af_vp["t"])
	if far_forearm_front:
		_cfg_2bone("arm_far", af_a, af_b, af_t, lm_arm, lm_arm, "arm", sh_f, el_f, ha_f, 1.0, 0, arm_prof, 0.06, sh_g_f, 0.0, fw_far, 2.0, 0.42, 0.65, 0.42, 7, facing_sign, 1)
		_cfg_2bone("arm_far_dist", af_a, af_b, af_t, lm_arm, lm_arm, "arm", sh_f, el_f, ha_f, 1.0, 0, arm_prof, 0.06, sh_g_f, 0.0, fw_far, 2.0, 0.42, 0.65, 0.42, 7, facing_sign, 2)
	else:
		_set_vis("arm_far_dist", false)
		_cfg_2bone("arm_far", af_a, af_b, af_t, lm_arm, lm_arm, "arm", sh_f, el_f, ha_f, 1.0, 0, arm_prof, 0.06, sh_g_f, 0.0, fw_far, 2.0, 0.42, 0.65, 0.42, 7, facing_sign, 0)

	var an_a: String = "arm_right_" + String(an_vp["va"])
	var an_b: String = "arm_right_" + String(an_vp["vb"])
	var an_t: float = float(an_vp["t"])
	if near_forearm_front:
		_cfg_2bone("arm_near", an_a, an_b, an_t, lm_arm, lm_arm, "arm", sh_n, el_n, ha_n, 1.0, 0, arm_prof, 0.06, sh_g_n, 0.0, fw_near, 2.1, 0.46, 0.70, 0.46, 7, facing_sign, 1)
		_cfg_2bone("arm_near_dist", an_a, an_b, an_t, lm_arm, lm_arm, "arm", sh_n, el_n, ha_n, 1.0, 0, arm_prof, 0.06, sh_g_n, 0.0, fw_near, 2.1, 0.46, 0.70, 0.46, 7, facing_sign, 2)
	else:
		_set_vis("arm_near_dist", false)
		_cfg_2bone("arm_near", an_a, an_b, an_t, lm_arm, lm_arm, "arm", sh_n, el_n, ha_n, 1.0, 0, arm_prof, 0.06, sh_g_n, 0.0, fw_near, 2.1, 0.46, 0.70, 0.46, 7, facing_sign, 0)

	# Автоматическая открытая ладонь для дальней руки, когда она опирается на землю (3-point landing!)
	var auto_hf_ovr: String = hand_far_override
	if auto_hf_ovr == "" and ha_f.y >= origin_px.y - 3.5:
		auto_hf_ovr = "open_palm"
	var hf_v: String = "hand_left_" + _pick_hand_view(arm_l_yaw, arm_far_foreshorten, auto_hf_ovr)
	var hn_v: String = "hand_right_" + _pick_hand_view(arm_r_yaw, arm_near_foreshorten, hand_near_override)
	var hpiv := Vector2(4.0, 3.5)
	var fa_dir_f: Vector2 = (ha_f - el_f).normalized() if ha_f.distance_squared_to(el_f) > 0.1 else Vector2.DOWN
	var fa_rot_f: float = 0.0 if auto_hf_ovr == "open_palm" else (atan2(fa_dir_f.y, fa_dir_f.x) - PI * 0.5)
	var fa_dir_n: Vector2 = (ha_n - el_n).normalized() if ha_n.distance_squared_to(el_n) > 0.1 else Vector2.DOWN
	var fa_rot_n: float = atan2(fa_dir_n.y, fa_dir_n.x) - PI * 0.5
	var h_sc_n := Vector2(1.0 + clampf(arm_near_foreshorten, 0.0, 1.0) * 0.14, 1.0 + clampf(arm_near_foreshorten, 0.0, 1.0) * 0.14)
	var h_sc_f := Vector2(1.0 + clampf(arm_far_foreshorten, 0.0, 1.0) * 0.14, 1.0 + clampf(arm_far_foreshorten, 0.0, 1.0) * 0.14)
	var lm_h := Vector4(1.0, 4.0, 7.0, 0.0)
	_cfg_rigid("hand_far", hf_v, hf_v, 0.0, lm_h, lm_h, ha_f + fa_dir_f * 1.05, hpiv, fa_rot_f, 1.0, h_sc_f, 0.0, 6, 4, 0.0)
	_cfg_rigid("hand_near", hn_v, hn_v, 0.0, lm_h, lm_h, ha_n + fa_dir_n * 1.05, hpiv, fa_rot_n, 1.0, h_sc_n, 0.0, 6, 4, 0.0)

	# ========================================================================== 4. МНОГОВИДОВЫЕ НОГИ + САПОГИ
	var leg_prof := Vector4(0.98, 0.96, 0.96, 0.98)
	var split_deg: float = absf(fposmod(p.leg_near.x - p.leg_far.x + 180.0, 360.0) - 180.0)
	var hip_g: float = clampf((split_deg - 28.0) / 85.0, 0.0, 1.0) * 0.12
	var lf_vp: Dictionary = _pick_limb_view_pair(leg_l_yaw, leg_far_foreshorten)
	var ln_vp: Dictionary = _pick_limb_view_pair(leg_r_yaw, leg_near_foreshorten)
	var lm_leg := Vector4(-2.8, 0.0, 2.8, 0.0)
	var l_near_dname: String = "near" if (z_hip_r >= -0.15 or leg_near_foreshorten > 0.25) else "far"
	var l_far_dname: String = "near" if (z_hip_l > 0.15 or leg_far_foreshorten > 0.25) else "far"
	var lw_f: float = 1.0 + clampf(leg_far_foreshorten, 0.0, 1.0) * 0.16
	var lw_n: float = 1.0 + clampf(leg_near_foreshorten, 0.0, 1.0) * 0.18

	_cfg_2bone("leg_far", "leg_" + l_far_dname + "_" + String(lf_vp["va"]), "leg_" + l_far_dname + "_" + String(lf_vp["vb"]), float(lf_vp["t"]), lm_leg, lm_leg, "leg", hip_f, kn_f, an_f, 1.0, 0, leg_prof, 0.07, hip_g, 0.0, lw_f, 2.4, 0.54, 0.72, 0.42, 7, facing_sign, 0)
	_cfg_2bone("leg_near", "leg_" + l_near_dname + "_" + String(ln_vp["va"]), "leg_" + l_near_dname + "_" + String(ln_vp["vb"]), float(ln_vp["t"]), lm_leg, lm_leg, "leg", hip_n, kn_n, an_n, 1.0, 0, leg_prof, 0.07, hip_g, 0.0, lw_n, 2.5, 0.58, 0.76, 0.46, 7, facing_sign, 0)

	# Многовидовые сапоги (автоматический `sole_kick` при высоком горизонтальном ударе ногой!)
	var auto_bn_ovr: String = boot_near_override
	if auto_bn_ovr == "" and norm_leg_n > 84.0 and absf(p.leg_near.y) < 25.0:
		auto_bn_ovr = "sole_kick"
	var bf_info: Dictionary = _pick_boot_view(leg_l_yaw, "000_front" if leg_far_foreshorten >= 0.42 else "")
	var bn_info: Dictionary = _pick_boot_view(leg_r_yaw, "000_front" if leg_near_foreshorten >= 0.42 else auto_bn_ovr)
	var foot_rad_f: float = deg_to_rad(float(j.get("foot_deg_f", 0.0)))
	var foot_rad_n: float = deg_to_rad(float(j.get("foot_deg_n", 0.0)))
	var b_sc_f := Vector2(1.0 + clampf(leg_far_foreshorten, 0.0, 1.0) * 0.14, 1.0 + clampf(leg_far_foreshorten, 0.0, 1.0) * 0.10)
	var b_sc_n := Vector2(1.0 + clampf(leg_near_foreshorten, 0.0, 1.0) * 0.14, 1.0 + clampf(leg_near_foreshorten, 0.0, 1.0) * 0.10)
	var lm_b := Vector4(2.0, 6.0, 11.0, 0.0)
	_cfg_rigid("boot_far", "boot_" + l_far_dname + "_" + String(bf_info["va"]), "boot_" + l_far_dname + "_" + String(bf_info["vb"]), float(bf_info["t"]), lm_b, lm_b, PFGrid.snap_vec2(an_f), bf_info["piv"] as Vector2, foot_rad_f, 1.0, b_sc_f, 0.0, 7, 4, 0.0)
	_cfg_rigid("boot_near", "boot_" + l_near_dname + "_" + String(bn_info["va"]), "boot_" + l_near_dname + "_" + String(bn_info["vb"]), float(bn_info["t"]), lm_b, lm_b, PFGrid.snap_vec2(an_n), bn_info["piv"] as Vector2, foot_rad_n, 1.0, b_sc_n, 0.0, 7, 4, 0.0)

	# ========================================================================== 5. 8-РАКУРСНЫЙ ВЕРХНИЙ ТОРС + НЕЗАВИСИМЫЙ ТАЗ/ЮБКА (§§26, 30)
	var auto_arch: float = spine_arch_px
	if absf(lean_deg) > 35.0:
		auto_arch -= clampf((absf(lean_deg) - 35.0) / 55.0, 0.0, 1.0) * 2.1
	var mid_spine: Vector2 = up_pelvis.lerp(neck, 0.50) + fw * auto_arch
	var br_t: Dictionary = _bracket_8(torso_atlas_yaw)
	var t_ka: String = String(br_t["ka"])
	var t_kb: String = String(br_t["kb"])
	var t_vt: float = float(br_t["t"])
	var t_warp_single: float = (t_vt - (1.0 if t_vt >= 0.5 else 0.0)) * 2.4 # для режима 1 (Single View Warp)
	var torso_prof := Vector4(1.00, 1.00 + clampf(absf(auto_arch) * 0.035, 0.0, 0.10), 1.00, 1.00)
	_cfg_2bone("torso", "torso_" + t_ka, "torso_" + t_kb, t_vt, _torso_lm_vec(t_ka), _torso_lm_vec(t_kb), "torso", up_pelvis, mid_spine, neck, -1.0, 0, torso_prof, 0.08, hip_g * 0.4, t_warp_single, 1.0, 1.9, 0.36, 0.22, 0.38, 7, facing_sign, 0)

	# Независимый таз + пояс + разрезная V-юбка плаща (pelvis_yaw_offset_deg!)
	var br_p: Dictionary = _bracket_8(pelvis_atlas_yaw)
	var p_ka: String = String(br_p["ka"])
	var p_kb: String = String(br_p["kb"])
	var p_vt: float = float(br_p["t"])
	var p_warp_single: float = (p_vt - (1.0 if p_vt >= 0.5 else 0.0)) * 2.2
	var pel_top: Vector2 = up_pelvis + up * 0.8
	var pel_mid: Vector2 = up_pelvis - up * 3.4
	var pel_bot: Vector2 = up_pelvis - up * 7.8
	_cfg_2bone("pelvis", "pelvis_" + p_ka, "pelvis_" + p_kb, p_vt, _pelvis_lm_vec(p_ka), _pelvis_lm_vec(p_kb), "pelvis", pel_top, pel_mid, pel_bot, 1.0, 0, Vector4(1.0, 1.0, 1.0, 1.02), 0.04, hip_g * 0.5, p_warp_single, 1.0, 1.5, 0.25, 0.15, 0.38, 7, facing_sign, 0)

	# 8-ракурсная пелерина
	var raise_f: float = clampf((p.arm_near.x - 28.0) / 80.0, 0.0, 1.0)
	var raise_b: float = clampf((-p.arm_near.x - 15.0) / 55.0, 0.0, 1.0)
	var cape_hw: float = 4.2 + 2.1 * broad_t
	var cape_back: Vector2 = up_pelvis - fw * (cape_hw + 0.3 * raise_b) + up * (10.1 + 1.4 * raise_b)
	var cape_mid: Vector2 = up_pelvis + fw * 0.2 + up * (11.9 + 0.5 * raise_f)
	var cape_front: Vector2 = up_pelvis + fw * (cape_hw + 0.3 * raise_f) + up * (10.1 + 1.5 * raise_f)
	var lm_c := Vector4(-5.0, 0.0, 5.0, 0.0)
	_cfg_2bone("capelet", "capelet_" + t_ka, "capelet_" + t_kb, t_vt, lm_c, lm_c, "capelet", cape_back, cape_mid, cape_front, -1.0, 1, Vector4(1.02, 1.02, 1.02, 1.02), 0.05, 0.0, 0.0, 1.0, 1.4, 0.24, 0.0, 0.36, 7, facing_sign, 0)

	# 5-ракурсная задняя пола плаща (орбитирует вокруг таза на phi = 180°!)
	var ct_vp: Dictionary = _pick_coat_tail_view(pelvis_atlas_yaw)
	var coat_pts: PackedVector2Array = sk.get_coat_points_canvas()
	var ct_shift_x: float = 2.6 * sin(th_p - PI) + 2.2 # при 90° Right -> -2.6+2.2=-0.4 (почти на месте), при 270° Left -> +4.8 (справа за спиной!)
	var snapped_coat := PackedVector2Array()
	for ci_p in range(coat_pts.size()):
		var cp: Vector2 = coat_pts[ci_p] + snap_d
		if broad_p > 0.15 or sin(th_p) < 0.0:
			# При развороте в 180°/270° хвост плаща плавно переходит на реальную спинную сторону!
			var base_back: Vector2 = up_pelvis + Vector2(ct_shift_x, float(ci_p) * 3.8 + 1.0)
			var w_3d: float = clampf(1.0 - maxf(0.0, sin(th_p)), 0.0, 1.0)
			cp = cp.lerp(base_back, w_3d * 0.72)
		snapped_coat.append(cp)
	_cfg_4chain("coat_tail", "coat_tail_" + String(ct_vp["va"]), "coat_tail_" + String(ct_vp["vb"]), float(ct_vp["t"]), snapped_coat, 1.05, 1.12, facing_sign)

	# Поясная сумка — СТРОГО на левом-заднем бедре (phi = -128°) с истинной 3D-орбитой (§15)!
	var bag_phi: float = deg_to_rad(-128.0)
	var bag_off_x: float = 4.9 * sin(th_p - bag_phi)
	var bag_pos: Vector2 = up_pelvis + fw * bag_off_x - up * 0.2 + bag_lag
	var bag_v: String = "tool_bag_" + _pick_bag_view(pelvis_atlas_yaw)
	var bag_rot: float = deg_to_rad(clampf(lean_deg * 0.35 + p.cloth_flare * 6.5, -55.0, 55.0))
	var lm_bag := Vector4(1.0, 4.5, 8.5, 0.0)
	_cfg_rigid("tool_bag", bag_v, bag_v, 0.0, lm_bag, lm_bag, bag_pos, Vector2(4.5, 1.5), bag_rot, 1.0, Vector2.ONE, 0.0, 7, 4, 0.0)

	# ========================================================================== 6. 10-РАКУРСНАЯ ГОЛОВА + ПУЧОК ВОЛОС (§§26, 31)
	var rel_head_deg: float = lean_deg - float(j["head_deg"]) + head_pitch_deg
	var br_h: Dictionary = _bracket_8(head_atlas_yaw)
	var h_ka: String = String(br_h["ka"])
	var h_kb: String = String(br_h["kb"])
	var h_vt: float = float(br_h["t"])
	var h_rot_rad: float = 0.0
	var h_piv := Vector2(9.0, 13.0)

	# При профиле вправо (около 90°) используем специальные вертикальные ракурсы head_090_up / head_090_down!
	var dist_from_90: float = absf(fposmod(head_atlas_yaw - 90.0 + 180.0, 360.0) - 180.0)
	if dist_from_90 < 18.0:
		if absf(rel_head_deg) <= 28.0:
			if rel_head_deg > 20.0:
				h_ka = "090_down"; h_kb = "090_down"; h_vt = 0.0
			elif rel_head_deg < -18.0:
				h_ka = "090_up"; h_kb = "090_up"; h_vt = 0.0; h_piv = Vector2(9.5, 13.0)
		else:
			if rel_head_deg > 28.0 and rel_head_deg < 75.0:
				h_ka = "090_down"; h_kb = "090_down"; h_vt = 0.0
				h_rot_rad = deg_to_rad(rel_head_deg - 20.0)
			else:
				h_rot_rad = deg_to_rad(rel_head_deg)
	else:
		if absf(rel_head_deg) > 24.0:
			h_rot_rad = deg_to_rad(rel_head_deg * 0.85)

	var h_anchor: Vector2 = PFGrid.snap_vec2(neck) if absf(h_rot_rad) < 0.002 else neck
	var h_single_warp: float = (h_vt - (1.0 if h_vt >= 0.5 else 0.0)) * 2.0
	_cfg_rigid("head", "head_" + h_ka, "head_" + h_kb, h_vt, _head_lm_vec(h_ka), _head_lm_vec(h_kb), h_anchor, h_piv, h_rot_rad, 1.0, Vector2.ONE, h_single_warp, 7, 4, 1.0)

	# Пучок волос (интерполированная позиция по семантическим точкам головы!)
	var hlm_a: Dictionary = _rig.get_landmarks("heads", h_ka)
	var hlm_b: Dictionary = _rig.get_landmarks("heads", h_kb)
	var bo_a: Array = hlm_a.get("bun_off", [-5.0, -7.0]) as Array
	var bo_b: Array = hlm_b.get("bun_off", bo_a) as Array
	var bun_vis_f: float = lerpf(float(hlm_a.get("bun_vis", 1.0)), float(hlm_b.get("bun_vis", 1.0)), h_vt)
	if bun_vis_f < 0.30:
		_set_vis("hair_bun", false)
	else:
		var bun_off := Vector2(lerpf(float(bo_a[0]), float(bo_b[0]), h_vt), lerpf(float(bo_a[1]), float(bo_b[1]), h_vt))
		var hlag: Vector2 = j.get("hair_lag", Vector2.ZERO) as Vector2
		var clag := Vector2(clampf(hlag.x * 0.40, -1.0, 1.0), clampf(hlag.y * 0.40, -0.9, 0.9))
		var bun_pos: Vector2 = h_anchor + bun_off.rotated(h_rot_rad) + Vector2(-clag.x, clag.y)
		# Ближайший ракурс пучка из {45, 90, 135, 180, 225}
		var best_ba: int = 90
		var best_bd: float = 999.0
		for ba in [45, 90, 135, 180, 225]:
			var dd: float = absf(fposmod(head_atlas_yaw - float(ba) + 180.0, 360.0) - 180.0)
			if dd < best_bd:
				best_bd = dd
				best_ba = ba
		var bv_name := "hair_bun_%03d" % best_ba
		var lm_bun := Vector4(1.0, 4.0, 7.0, 0.0)
		_cfg_rigid("hair_bun", bv_name, bv_name, 0.0, lm_bun, lm_bun, bun_pos, Vector2(4.0, 4.0), h_rot_rad, 1.0, Vector2.ONE, 0.0, 7, 4, 0.0)

	# ========================================================================== 7. 6-РАКУРСНЫЙ ЛАТУННЫЙ КАМЕРТОН (§37)
	if p.item_hand == 3:
		_set_vis("weapon_front", false)
		_set_vis("weapon_back", false)
	else:
		# Якорь оружия смещается вместе с визуальной позицией кисти (включая перспективное укорочение руки!)
		var raw_ha_n: Vector2 = (j["hand_n"] as Vector2) + snap_d
		var raw_w_anchor: Vector2 = (j["item_anchor"] as Vector2) + snap_d
		var w_anchor: Vector2 = ha_n + (raw_w_anchor - raw_ha_n)
		var w_deg: float = float(j["item_angle_deg"])
		var w_rot: float = deg_to_rad(-w_deg)
		var w_view: String = "tuning_fork_" + _pick_weapon_view(weapon_yaw_deg, weapon_foreshorten)
		var tf_a: Dictionary = _rig.get_anchor("tuning_fork")
		var butt_y: float = float(tf_a.get("butt_y", 2.0))
		var tip_y: float = float(tf_a.get("tip_y_toward", 22.0)) if w_view == "tuning_fork_toward_cam" else (float(tf_a.get("tip_y_away", 19.0)) if w_view == "tuning_fork_away_cam" else float(tf_a.get("tip_y", 25.0)))
		var grip_y: float = lerpf(butt_y, tip_y, clampf(p.item_grip, 0.0, 1.0))
		var tf_piv := Vector2(6.0, grip_y)
		var w_scale := Vector2(1.0 + clampf(weapon_foreshorten, 0.0, 1.0) * 0.10, 1.0 - clampf(absf(weapon_foreshorten), 0.0, 1.0) * 0.14)
		var lm_w := Vector4(2.0, 6.0, 10.0, 0.0)
		if wpn_in_front:
			_set_vis("weapon_back", false)
			_cfg_rigid("weapon_front", w_view, w_view, 0.0, lm_w, lm_w, w_anchor, tf_piv, w_rot, 1.0, w_scale, 0.0, 7, 4, 0.0)
		else:
			_set_vis("weapon_front", false)
			_cfg_rigid("weapon_back", w_view, w_view, 0.0, lm_w, lm_w, w_anchor, tf_piv, w_rot, 1.0, w_scale, 0.0, 7, 4, 0.0)

	if _color_vp != null:
		_color_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _id_vp != null:
		_id_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	diag_last_update_usec = Time.get_ticks_usec() - t0
	diag_total_updates += 1
