@tool
class_name PFExpPixelSkin2D
extends Node2D
## Экспериментальный рендерер пиксельного скиннинга (Mira C — Experimental Pixel Skinning Renderer).
##
## Конвейер строго соблюдает архитектуру Pixel Forge:
##   Existing Animation System -> Existing PFPixelSkeleton2D -> Final Logical Pose
##   -> PFExpPixelSkin2D (2-pass GPU Volume-Preserving 3x RotSprite Skinning) -> High-Quality 1x Pixel Sprite!
##
## Особенности алгоритма:
## 1) Цельные 2-костные конечности (arm_near/far, leg_near/far) с непрерывной квадратичной Bézier-дугой
##    сустава, сохранением внешнего объёма колена/локтя и складкой ткани на внутреннем сгибе (0 разрывов!).
## 2) Гибкий 2-костный позвоночник торса (pelvis -> curved_chest -> neck) с 3 переиспользуемыми ракурсами
##    разворота (side / front34 / back34) и динамической пелериной, приподнимающейся за рукой.
## 3) 4-точечная непрерывная деформация задней полы плаща вдоль существующей цепи _coat_pts скелета.
## 4) Раздельные правила деформации (§7):
##    - Голова: 5 чётких ракурсов (fwd/up/down/front34/back34) без искажения в нормальных углах (|ang|<=24°)
##      + 3x EPX RotSprite при экстремальных наклонах и переворотах в перекате!
##    - Пучок волос: отдельный подвижный слой с инерцией hair_lag.
##    - Сапоги, кисти, поясная сумка и латунный камертон: 100% жёсткий 3x EPX RotSprite (0 резиновости,
##      плавное вращение 0..360° без скачков по 45°, защита тонких зубцов камертона).
## 5) Динамический порядок слоёв при разворотах корпуса (body_yaw) и переносе оружия (item_front).
## 6) Pass 2 композитинг: 1px внутренние тени разделения между перекрывающимися частями тела
##    (общие PartID для стыков «нога+сапог», «рука+кисть», «голова+пучок» -> 0 швов на суставах!),
##    холодный контровой свет по спине и селективная 1px внешняя обводка строго в палитре Миры.

const LIMB_SHADER_PATH := "res://experiments/pixel_skinning/renderer/pf_exp_limb_skin.gdshader"
const RIGID_SHADER_PATH := "res://experiments/pixel_skinning/renderer/pf_exp_rigid_rotsprite.gdshader"
const COMP_SHADER_PATH := "res://experiments/pixel_skinning/renderer/pf_exp_composite.gdshader"

# Группы PartID (одинаковый ID у состыкованных частей, чтобы не было лишней чёрной полосы на лодыжке/запястье!)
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
@export var parts_dir: String = PFExpPartRig.DEFAULT_PARTS_DIR
@export var canvas_size: Vector2i = Vector2i(112, 104)
@export var origin_px: Vector2 = Vector2(56.0, 94.0)
@export var manual_pipeline_mode: bool = true

## Опциональный угол разворота корпуса вокруг вертикальной оси (-180..+180°):
## 0° = классический профиль 3/4 вправо; +45..+90° = разворот грудью 3/4 к камере;
## -45..-120° = разворот спиной 3/4 к камере (для вращательного удара в комбо!).
## Может задаваться напрямую или мягко оцениваться из позы.
@export var body_yaw_deg: float = 0.0
## Дополнительный изгиб позвоночника (прогиб/группировка в перекате и замахе, px по нормали).
@export var spine_arch_px: float = 0.0
## Сдвиг-инерция сумки.
@export var bag_lag: Vector2 = Vector2.ZERO
## Флаг для режима честного отключения внутренних теней/релайта при диагностике.
@export var enable_relight: bool = true
@export var enable_inner_sep: bool = true
@export var enable_rim: bool = true

var _skeleton: PFPixelSkeleton2D = null
var _rig: PFExpPartRig = null
var _limb_shader: Shader = null
var _rigid_shader: Shader = null
var _comp_shader: Shader = null

var _color_vp: SubViewport = null
var _id_vp: SubViewport = null
var _out_sprite: Sprite2D = null
var _comp_mat: ShaderMaterial = null

# Слои: slot_name -> { "color_rect": ColorRect, "id_rect": ColorRect, "color_mat": ShaderMaterial, "id_mat": ShaderMaterial, "kind": "limb"|"rigid" }
var _layers: Dictionary = {}
var _last_head_key: String = "fwd"

# Профилирование стоимости CPU-обновления (мкс)
var diag_last_update_usec: int = 0
var diag_total_updates: int = 0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_bind_skeleton()
	_rig = PFExpPartRig.get_or_load(parts_dir)
	_limb_shader = ResourceLoader.load(LIMB_SHADER_PATH) as Shader
	_rigid_shader = ResourceLoader.load(RIGID_SHADER_PATH) as Shader
	_comp_shader = ResourceLoader.load(COMP_SHADER_PATH) as Shader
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


func get_rig() -> PFExpPartRig:
	return _rig


func _ensure_pipeline() -> void:
	if _color_vp == null:
		_color_vp = _make_subviewport("_ExpColorVP")
		add_child(_color_vp)
	if _id_vp == null:
		_id_vp = _make_subviewport("_ExpIdVP")
		add_child(_id_vp)

	if _layers.is_empty():
		var defs: Array[Array] = [
			["arm_far", "limb"],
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
			["hand_near", "rigid"],
			["capelet", "limb"],
			["weapon_front", "rigid"],
		]
		for d in defs:
			_create_layer(String(d[0]), String(d[1]))

	if _out_sprite == null:
		_out_sprite = Sprite2D.new()
		_out_sprite.name = "_ExpSkinOutput"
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


func _set_layer_both(slot: String, param: String, val: Variant) -> void:
	var ld: Dictionary = _layers[slot] as Dictionary
	(ld["color_mat"] as ShaderMaterial).set_shader_parameter(param, val)
	(ld["id_mat"] as ShaderMaterial).set_shader_parameter(param, val)


func _set_layer_visible(slot: String, vis: bool) -> void:
	var ld: Dictionary = _layers[slot] as Dictionary
	(ld["color_rect"] as ColorRect).visible = vis
	(ld["id_rect"] as ColorRect).visible = vis


func _set_layer_z(slot: String, z_val: int, depth_rank: float, part_id: float, sep_mode: float) -> void:
	var ld: Dictionary = _layers[slot] as Dictionary
	(ld["color_rect"] as ColorRect).z_index = z_val
	(ld["id_rect"] as ColorRect).z_index = z_val
	_set_layer_both(slot, "u_depth_rank", depth_rank)
	_set_layer_both(slot, "u_part_id", part_id)
	_set_layer_both(slot, "u_sep_mode", sep_mode)


func _set_layer_tex(slot: String, part_name: String) -> void:
	var t: ImageTexture = _rig.get_tex(part_name)
	var sz: Vector2 = _rig.get_size_1x(part_name)
	_set_layer_both(slot, "u_part_tex", t)
	_set_layer_both(slot, "u_src_size_1x", sz)


static func _bbox_of_pts(pts: Array[Vector2], margin: float, csize: Vector2i) -> Vector4:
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


func _configure_2bone(
	slot: String,
	part_name: String,
	meta_key: String,
	p0: Vector2,
	p1: Vector2,
	p2: Vector2,
	normal_flip: float,
	swap_uv: int,
	width_scale: float,
	joint_round: float,
	vol_bulge: float,
	crease_str: float,
	relight_str: float,
	alpha_thr: int,
	facing_sign: float
) -> void:
	_set_layer_visible(slot, true)
	_set_layer_tex(slot, part_name)
	var m: Dictionary = _rig.meta.get(meta_key, {}) as Dictionary
	_set_layer_both(slot, "u_mode", 0)
	_set_layer_both(slot, "u_p0", p0)
	_set_layer_both(slot, "u_p1", p1)
	_set_layer_both(slot, "u_p2", p2)
	_set_layer_both(slot, "u_tex_u_start", float(m.get("u_start", 2.0)))
	_set_layer_both(slot, "u_tex_u_joint", float(m.get("u_joint", 10.0)))
	_set_layer_both(slot, "u_tex_u_end", float(m.get("u_end", 18.0)))
	_set_layer_both(slot, "u_tex_v_center", float(m.get("v_center", 5.0)))
	_set_layer_both(slot, "u_pad_start", float(m.get("pad_start", 1.6)))
	_set_layer_both(slot, "u_pad_end", float(m.get("pad_end", 1.8)))
	_set_layer_both(slot, "u_normal_flip", normal_flip)
	_set_layer_both(slot, "u_swap_uv", swap_uv)
	_set_layer_both(slot, "u_width_scale", width_scale)
	_set_layer_both(slot, "u_joint_roundness", joint_round)
	_set_layer_both(slot, "u_volume_bulge", vol_bulge)
	_set_layer_both(slot, "u_crease_strength", crease_str)
	_set_layer_both(slot, "u_relight_strength", relight_str if enable_relight else 0.0)
	_set_layer_both(slot, "u_alpha_threshold", alpha_thr)
	_set_layer_both(slot, "u_detail_priority", 1.0)
	_set_layer_both(slot, "u_facing_sign", facing_sign)
	var margin: float = maxf(8.0, width_scale * 7.0 + maxf(float(m.get("pad_start", 2.0)), float(m.get("pad_end", 2.0))))
	_set_layer_both(slot, "u_bbox", _bbox_of_pts([p0, p1, p2], margin, canvas_size))


func _configure_4chain(
	slot: String,
	part_name: String,
	meta_key: String,
	pts: PackedVector2Array,
	width_scale: float,
	facing_sign: float
) -> void:
	if pts.size() < 4:
		_set_layer_visible(slot, false)
		return
	_set_layer_visible(slot, true)
	_set_layer_tex(slot, part_name)
	var m: Dictionary = _rig.meta.get(meta_key, {}) as Dictionary
	_set_layer_both(slot, "u_mode", 1)
	_set_layer_both(slot, "u_p0", pts[0])
	_set_layer_both(slot, "u_p1", pts[1])
	_set_layer_both(slot, "u_p2", pts[2])
	_set_layer_both(slot, "u_p3", pts[3])
	_set_layer_both(slot, "u_tex_u_start", float(m.get("u_start", 1.5)))
	_set_layer_both(slot, "u_tex_u_end", float(m.get("u_end", 17.5)))
	_set_layer_both(slot, "u_tex_v_center", float(m.get("v_center", 4.5)))
	_set_layer_both(slot, "u_pad_start", float(m.get("pad_start", 1.0)))
	_set_layer_both(slot, "u_pad_end", float(m.get("pad_end", 1.5)))
	_set_layer_both(slot, "u_normal_flip", 1.0)
	_set_layer_both(slot, "u_swap_uv", 0)
	_set_layer_both(slot, "u_width_scale", width_scale)
	_set_layer_both(slot, "u_relight_strength", 0.50 if enable_relight else 0.0)
	_set_layer_both(slot, "u_alpha_threshold", 4)
	_set_layer_both(slot, "u_detail_priority", 1.0)
	_set_layer_both(slot, "u_facing_sign", facing_sign)
	_set_layer_both(slot, "u_bbox", _bbox_of_pts([pts[0], pts[1], pts[2], pts[3]], 7.5, canvas_size))


func _configure_rigid(
	slot: String,
	part_name: String,
	pos: Vector2,
	pivot: Vector2,
	rot_rad: float,
	flip_x: float = 1.0,
	alpha_thr: int = 4,
	preserve_eye: float = 0.0
) -> void:
	_set_layer_visible(slot, true)
	_set_layer_tex(slot, part_name)
	var sz: Vector2 = _rig.get_size_1x(part_name)
	_set_layer_both(slot, "u_pos", pos)
	_set_layer_both(slot, "u_pivot", pivot)
	_set_layer_both(slot, "u_rot_rad", rot_rad)
	_set_layer_both(slot, "u_flip_x", flip_x)
	_set_layer_both(slot, "u_alpha_threshold", alpha_thr)
	_set_layer_both(slot, "u_detail_priority", 1.0)
	_set_layer_both(slot, "u_preserve_dark_eye", preserve_eye)
	var r: float = maxf(sz.x, sz.y) + 2.0
	_set_layer_both(slot, "u_bbox", _bbox_of_pts([pos], r, canvas_size))


func _resolve_head_pitch_key(rel_head_deg: float) -> String:
	var hys: float = 6.0
	if _last_head_key == "down":
		if rel_head_deg < 22.0 - hys:
			_last_head_key = "up" if rel_head_deg < -19.0 else "fwd"
	elif _last_head_key == "up":
		if rel_head_deg > -19.0 + hys:
			_last_head_key = "down" if rel_head_deg > 22.0 else "fwd"
	else:
		if rel_head_deg > 22.0:
			_last_head_key = "down"
		elif rel_head_deg < -19.0:
			_last_head_key = "up"
	return _last_head_key


## Главный проход: читает рассчитанную логическую позу существующего PFPixelSkeleton2D
## и обновляет все GPU-слои скиннинга, динамического Z-порядка и композитинга!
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
		_comp_mat.set_shader_parameter("u_inner_sep_enabled", 1.0 if enable_inner_sep else 0.0)
		_comp_mat.set_shader_parameter("u_rim_enabled", 1.0 if enable_rim else 0.0)

	# Единый root-relative pixel snap для стабильности верхней части тела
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

	# Вычисляем состояние разворота корпуса (yaw: 0=side, >+30=front34, <-30=back34)
	var yaw_norm: float = fposmod(body_yaw_deg + 180.0, 360.0) - 180.0
	var is_back_turn: bool = yaw_norm < -32.0 and yaw_norm > -148.0
	var is_front_turn: bool = yaw_norm > 32.0 and yaw_norm < 148.0
	var is_flipped_yaw: bool = absf(yaw_norm) >= 135.0
	var torso_view: String = "torso_back34" if is_back_turn else ("torso_front34" if is_front_turn else "torso_side")

	# Контролируемое перспективное сужение корпуса при развороте в профиль/полуоборот
	var torso_w_scale: float = 1.0 + 0.08 * absf(sin(deg_to_rad(yaw_norm)))

	# ========================================================================== ДИНАМИЧЕСКИЙ ПОРЯДОК СЛОЁВ (§10)
	# В обычном ракурсе: far_arm -> weapon_back -> far_leg -> coat_tail -> bag -> near_leg -> torso -> hair_bun -> head -> near_arm -> capelet -> weapon_front
	# При развороте спиной (is_back_turn, вращательный удар комбо):
	# - coat_tail и tool_bag выходят ПЕРЕД торсом (видна спина и развивающийся плащ!);
	# - ближняя и дальняя руки меняются ролями глубины для реального объёмного оборота!
	var z_arm_f: int = 10
	var z_wpn_b: int = 15
	var z_leg_f: int = 20
	var z_tail: int = 25
	var z_bag: int = 28
	var z_leg_n: int = 35
	var z_torso: int = 45
	var z_bun: int = 50
	var z_head: int = 55
	var z_arm_n: int = 65
	var z_cape: int = 72
	var z_wpn_f: int = 85

	if is_back_turn:
		# Спина обращена ближе к зрителю -> дальняя рука уходит вглубь, плащ, сумка и пучок выходят вперёд!
		z_arm_n = 14
		z_arm_f = 64
		z_torso = 44
		z_cape = 52
		z_tail = 56
		z_bag = 58
		z_head = 60
		z_bun = 63 # пучок поверх затылка!
	elif is_flipped_yaw:
		# Полный поворот на ~180° — руки и ноги меняются глубиной
		z_arm_n = 12
		z_arm_f = 65
		z_leg_n = 20
		z_leg_f = 35

	# Если ближняя рука поднята высоко (перекат или удар сверху), пелерина остаётся поверх плеча, но не режет предплечье
	var arm_n_raised: float = clampf((p.arm_near.x - 45.0) / 85.0, 0.0, 1.0)
	if arm_n_raised > 0.65 and not is_back_turn:
		z_cape = 60 # рука свободно проходит перед краем поднятой пелерины!
	if absf(lean_deg) > 70.0 and not is_back_turn:
		# В глубоком перекате голова остаётся читаемой поверх пелерины
		z_head = 76
		z_bun = 74

	# Назначаем Z-порядок и глубины (depth_rank) для Pass 2 внутренних разделительных теней!
	_set_layer_z("arm_far", z_arm_f, float(z_arm_f), PID_ARM_FAR, 1.0)
	_set_layer_z("hand_far", z_arm_f + 1, float(z_arm_f), PID_ARM_FAR, 1.0)
	_set_layer_z("weapon_back", z_wpn_b, float(z_wpn_b), PID_WEAPON_BACK, 2.0)
	_set_layer_z("leg_far", z_leg_f, float(z_leg_f), PID_LEG_FAR, 1.0)
	_set_layer_z("boot_far", z_leg_f + 1, float(z_leg_f), PID_LEG_FAR, 1.0)
	_set_layer_z("coat_tail", z_tail, float(z_tail), PID_COAT_TAIL, 1.0)
	_set_layer_z("tool_bag", z_bag, float(z_bag), PID_TOOL_BAG, 1.0)
	_set_layer_z("leg_near", z_leg_n, float(z_leg_n), PID_LEG_NEAR, 2.0)
	_set_layer_z("boot_near", z_leg_n + 1, float(z_leg_n), PID_LEG_NEAR, 2.0)
	_set_layer_z("torso", z_torso, float(z_torso), PID_TORSO, 1.0)
	_set_layer_z("hair_bun", z_bun, float(z_head), PID_HEAD, 1.0)
	_set_layer_z("head", z_head, float(z_head), PID_HEAD, 2.0)
	_set_layer_z("arm_near", z_arm_n, float(z_arm_n), PID_ARM_NEAR, 2.0)
	_set_layer_z("hand_near", z_arm_n + 1, float(z_arm_n), PID_ARM_NEAR, 2.0)
	_set_layer_z("capelet", z_cape, float(z_cape), PID_CAPELET, 1.0)
	_set_layer_z("weapon_front", z_wpn_f, float(z_wpn_f), PID_WEAPON_FRONT, 2.0)

	# ========================================================================== 1. ЦЕЛЬНЫЕ 2-КОСТНЫЕ РУКИ (CVP-Skinning)
	_configure_2bone("arm_far", "arm_far", "arm_far", sh_f, el_f, ha_f, 1.0, 0, 1.0, 2.1, 0.45, 0.75, 0.55, 5, facing_sign)
	_configure_2bone("arm_near", "arm_near", "arm_near", sh_n, el_n, ha_n, 1.0, 0, 1.0, 2.2, 0.50, 0.85, 0.65, 5, facing_sign)

	# Жёсткие кисти-перчатки на концах предплечий (ориентированы по оси предплечья!)
	var fa_dir_f: Vector2 = (ha_f - el_f).normalized() if ha_f.distance_squared_to(el_f) > 0.1 else Vector2.DOWN
	var fa_rot_f: float = atan2(fa_dir_f.y, fa_dir_f.x) - PI * 0.5
	var hand_piv_arr: Array = (_rig.meta.get("hand", {}) as Dictionary).get("pivot", [3.0, 3.0]) as Array
	var hand_piv := Vector2(float(hand_piv_arr[0]), float(hand_piv_arr[1]))
	_configure_rigid("hand_far", "hand_far", ha_f + fa_dir_f * 1.1, hand_piv, fa_rot_f, 1.0, 4, 0.0)

	var fa_dir_n: Vector2 = (ha_n - el_n).normalized() if ha_n.distance_squared_to(el_n) > 0.1 else Vector2.DOWN
	var fa_rot_n: float = atan2(fa_dir_n.y, fa_dir_n.x) - PI * 0.5
	_configure_rigid("hand_near", "hand_near", ha_n + fa_dir_n * 1.1, hand_piv, fa_rot_n, 1.0, 4, 0.0)

	# ========================================================================== 2. ЦЕЛЬНЫЕ 2-КОСТНЫЕ НОГИ + ЖЁСТКИЕ САПОГИ
	_configure_2bone("leg_far", "leg_far", "leg_far", hip_f, kn_f, an_f, 1.0, 0, 1.08, 2.8, 0.78, 0.85, 0.55, 5, facing_sign)
	_configure_2bone("leg_near", "leg_near", "leg_near", hip_n, kn_n, an_n, 1.0, 0, 1.08, 2.9, 0.82, 0.90, 0.65, 5, facing_sign)

	# Жёсткие сапоги через 3x RotSprite (в опоре строго по foot_deg, в перекате/прыжке естественно следуют углу голени!)
	var boot_piv_arr: Array = (_rig.meta.get("boot", {}) as Dictionary).get("pivot", [4.0, 2.5]) as Array
	var boot_piv := Vector2(float(boot_piv_arr[0]), float(boot_piv_arr[1]))
	var foot_rad_f: float = deg_to_rad(float(j.get("foot_deg_f", 0.0)))
	var foot_rad_n: float = deg_to_rad(float(j.get("foot_deg_n", 0.0)))
	_configure_rigid("boot_far", "boot_far", PFGrid.snap_vec2(an_f), boot_piv, foot_rad_f, 1.0, 4, 0.0)
	_configure_rigid("boot_near", "boot_near", PFGrid.snap_vec2(an_n), boot_piv, foot_rad_n, 1.0, 4, 0.0)

	# ========================================================================== 3. ГИБКИЙ 2-КОСТНЫЙ ТОРС + ПЕЛЕРИНА + ПОЛА ПЛАЩА + СУМКА
	# Вычисляем промежуточный сустав позвоночника (грудь) с естественным изгибом при группировке/перекате/замахе!
	var auto_arch: float = spine_arch_px
	if absf(lean_deg) > 35.0:
		# В глубоком наклоне или перекате позвоночник мягко округляется (спина дугой!)
		auto_arch -= clampf((absf(lean_deg) - 35.0) / 55.0, 0.0, 1.0) * 2.2
	var mid_spine: Vector2 = up_pelvis.lerp(neck, 0.50) + fw * auto_arch
	var torso_nflip: float = 1.0 if is_flipped_yaw else -1.0
	_configure_2bone("torso", torso_view, "torso", up_pelvis, mid_spine, neck, torso_nflip, 0, torso_w_scale, 2.0, 0.35, 0.30, 0.55, 5, facing_sign)

	# Динамическая пелерина: 2-костная дуга (back_hem -> collar -> front_hem), приподнимается за ближней рукой!
	var raise_f: float = clampf((p.arm_near.x - 30.0) / 80.0, 0.0, 1.0)
	var raise_b: float = clampf((-p.arm_near.x - 15.0) / 55.0, 0.0, 1.0)
	var cape_back: Vector2 = up_pelvis - fw * (4.1 + 0.3 * raise_b) + up * (10.3 + 1.4 * raise_b)
	var cape_mid: Vector2 = up_pelvis + fw * 0.2 + up * (11.8 + 0.5 * raise_f)
	var cape_front: Vector2 = up_pelvis + fw * (4.2 + 0.3 * raise_f) + up * (10.3 + 1.6 * raise_f)
	_configure_2bone("capelet", "capelet", "capelet", cape_back, cape_mid, cape_front, -1.0, 1, 1.0, 1.3, 0.25, 0.0, 0.50, 4, facing_sign)

	# Задняя пола плаща вдоль существующей 4-точечной цепи _coat_pts!
	var coat_pts: PackedVector2Array = sk.get_coat_points_canvas()
	var snapped_coat := PackedVector2Array()
	for cp in coat_pts:
		snapped_coat.append(cp + snap_d)
	_configure_4chain("coat_tail", "coat_tail", "coat_tail", snapped_coat, 1.15, facing_sign)

	# Поясная кожаная сумка (жёсткий маятник у заднего бедра)
	var bag_pos: Vector2 = up_pelvis - fw * 4.4 - up * 0.2 + bag_lag
	var bag_piv_arr: Array = (_rig.meta.get("tool_bag", {}) as Dictionary).get("pivot", [3.5, 1.0]) as Array
	var bag_piv := Vector2(float(bag_piv_arr[0]), float(bag_piv_arr[1]))
	var bag_rot: float = deg_to_rad(clampf(lean_deg * 0.35 + p.cloth_flare * 8.0, -55.0, 55.0))
	_configure_rigid("tool_bag", "tool_bag", bag_pos, bag_piv, bag_rot, 1.0, 4, 0.0)

	# ========================================================================== 4. ГОЛОВА (5 РАКУРСОВ + ROT-SPRITE В ПЕРЕКАТЕ) + ПУЧОК ВОЛОС
	var rel_head_deg: float = lean_deg - float(j["head_deg"])
	var head_view: String = "head_fwd"
	var head_rot_rad: float = 0.0
	var head_flip_x: float = -1.0 if is_flipped_yaw else 1.0

	if is_back_turn:
		head_view = "head_back34"
		if absf(rel_head_deg) > 26.0:
			head_rot_rad = deg_to_rad(rel_head_deg * 0.85)
	elif is_front_turn:
		head_view = "head_front34"
		if absf(rel_head_deg) > 26.0:
			head_rot_rad = deg_to_rad(rel_head_deg * 0.85)
	else:
		# В обычных позах (|угол| <= 26°) — 100% чёткие пиксельные спрайты fwd/up/down БЕЗ вращения!
		# В экстремальных наклонах и переворотах (перекат!) — плавный 3x EPX RotSprite с защитой глаза!
		if absf(rel_head_deg) <= 28.0:
			var hk: String = _resolve_head_pitch_key(rel_head_deg)
			head_view = "head_" + hk
			head_rot_rad = 0.0
		else:
			head_view = "head_down" if rel_head_deg > 28.0 and rel_head_deg < 75.0 else "head_fwd"
			var base_off: float = 20.0 if head_view == "head_down" else 0.0
			head_rot_rad = deg_to_rad(rel_head_deg - base_off)

	var hpivs: Dictionary = _rig.meta.get("head_pivots", {}) as Dictionary
	var hkey_short: String = head_view.substr(5)
	var hp_arr: Array = hpivs.get(hkey_short, [8.0, 12.0]) as Array
	var head_piv := Vector2(float(hp_arr[0]), float(hp_arr[1]))
	var head_anchor: Vector2 = PFGrid.snap_vec2(neck) if absf(head_rot_rad) < 0.002 else neck
	_configure_rigid("head", head_view, head_anchor, head_piv, head_rot_rad, head_flip_x, 4, 1.0)

	# Отдельный подвижный пучок волос с бронзовой шпилькой и инерцией hair_lag
	var hlag: Vector2 = j.get("hair_lag", Vector2.ZERO) as Vector2
	var bun_local_off := Vector2(-6.0 * head_flip_x, -7.2)
	if is_back_turn:
		bun_local_off = Vector2(-2.2, -7.0)
	elif is_front_turn:
		bun_local_off = Vector2(-5.4, -7.4)
	var bun_pos: Vector2 = head_anchor + bun_local_off.rotated(head_rot_rad) + Vector2(-hlag.x * 0.75, hlag.y * 0.65)
	var bun_piv_arr: Array = (_rig.meta.get("hair_bun", {}) as Dictionary).get("pivot", [3.5, 3.0]) as Array
	var bun_piv := Vector2(float(bun_piv_arr[0]), float(bun_piv_arr[1]))
	_configure_rigid("hair_bun", "hair_bun", bun_pos, bun_piv, head_rot_rad, head_flip_x, 4, 0.0)

	# ========================================================================== 5. ЖЁСТКИЙ ЛАТУННЫЙ КАМЕРТОН (3x EPX RotSprite 0..360°!)
	if p.item_hand == 3:
		_set_layer_visible("weapon_front", false)
		_set_layer_visible("weapon_back", false)
	else:
		var w_anchor: Vector2 = (j["item_anchor"] as Vector2) + snap_d
		var w_deg: float = float(j["item_angle_deg"])
		# В текстуре tuning_fork.png рукоять->зубцы идут строго ВНИЗ (+Y, т.е. adir(0) = (0, +1)).
		# adir(w_deg) = (sin(w), cos(w)) -> поворот +Y в (sin(w), cos(w)) = rot(-w_deg)!
		var w_rot: float = deg_to_rad(-w_deg)
		var tf_meta: Dictionary = _rig.meta.get("tuning_fork", {}) as Dictionary
		var butt_y: float = float(tf_meta.get("butt_y", 2.0))
		var tip_y: float = float(tf_meta.get("tip_y", 25.0))
		var grip_y: float = lerpf(butt_y, tip_y, clampf(p.item_grip, 0.0, 1.0))
		var tf_piv := Vector2(5.0, grip_y)

		var draw_front: bool = p.item_front
		if draw_front:
			_set_layer_visible("weapon_back", false)
			_configure_rigid("weapon_front", "tuning_fork", w_anchor, tf_piv, w_rot, 1.0, 5, 0.0)
		else:
			_set_layer_visible("weapon_front", false)
			_configure_rigid("weapon_back", "tuning_fork", w_anchor, tf_piv, w_rot, 1.0, 5, 0.0)

	# Запускаем обновление обоих синхронных 96x80 SubViewport
	if _color_vp != null:
		_color_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _id_vp != null:
		_id_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	diag_last_update_usec = Time.get_ticks_usec() - t0
	diag_total_updates += 1
