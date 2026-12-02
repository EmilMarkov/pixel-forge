@tool
class_name PFIKSolver2D
extends Node2D
## Аналитический 2-костный решатель обратной кинематики Pixel Forge v3:
## - Точная теорема косинусов с вычислением ОБЕИХ костей строго по ограниченной цели (без излома на границе досягаемости);
## - Ограничения угла сгиба сустава (min_bend_deg..max_bend_deg);
## - Стабильное направление колена/локтя + диагностика досягаемости (clamped, reach_ratio, error_px).

@export_range(3.0, 64.0, 1.0) var upper_length: float = 11.0:
	set(v):
		upper_length = maxf(2.0, v)
		solve()

@export_range(3.0, 64.0, 1.0) var lower_length: float = 11.0:
	set(v):
		lower_length = maxf(2.0, v)
		solve()

@export_enum("Bend Forward (+1):-1", "Bend Alternate (-1):1") var bend_choice: int = 1:
	set(v):
		bend_choice = v
		bend_direction = float(v)
		solve()

var bend_direction: float = 1.0

@export_group("Joint Limits")
@export_range(0.0, 60.0, 1.0) var min_bend_deg: float = 2.0
@export_range(60.0, 175.0, 1.0) var max_bend_deg: float = 155.0

@export var target_position: Vector2 = Vector2(14.0, 8.0):
	set(v):
		target_position = v
		solve()

@export var target_node_path: NodePath = NodePath("")
@export var upper_bone_path: NodePath = NodePath("")
@export var lower_bone_path: NodePath = NodePath("")
@export var manual_update: bool = false

@export_group("Pixel Render")
@export var draw_pixel_limb: bool = true:
	set(v):
		draw_pixel_limb = v
		queue_redraw()

@export_range(1, 6, 1) var limb_thickness: int = 3:
	set(v):
		limb_thickness = v
		queue_redraw()

@export var limb_color: Color = Color("#9cb6e0"):
	set(v):
		limb_color = v
		queue_redraw()

@export var limb_highlight: Color = Color("#e3f0ff"):
	set(v):
		limb_highlight = v
		queue_redraw()

@export var outline_color: Color = Color("#121626"):
	set(v):
		outline_color = v
		queue_redraw()

@export var joint_color: Color = Color("#ffd578"):
	set(v):
		joint_color = v
		queue_redraw()

@export var snap_to_pixel: bool = true

var _joint_local: Vector2 = Vector2(8.0, 4.0)
var _end_local: Vector2 = Vector2(14.0, 8.0)
var _last_clamped: bool = false
var _last_error_px: float = 0.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = unshaded
	solve()


## Математически точное 2-костное IK с ограничениями сгиба сустава.
## Работает в стандартной системе Godot (+X вправо, +Y вниз).
static func solve_two_bone(
	root: Vector2,
	target: Vector2,
	len_upper: float,
	len_lower: float,
	bend_dir: float = 1.0,
	min_bend: float = 2.0,
	max_bend: float = 155.0
) -> Dictionary:
	var lu: float = maxf(0.5, len_upper)
	var ll: float = maxf(0.5, len_lower)
	var diff: Vector2 = target - root
	var raw_d: float = diff.length()

	# Границы расстояния с учётом угловых ограничений сустава (теорема косинусов!)
	var min_b: float = clampf(min_bend, 0.5, 170.0)
	var max_b: float = clampf(max_bend, min_b + 1.0, 178.0)
	var max_reach_ang: float = sqrt(maxf(0.01, lu * lu + ll * ll + 2.0 * lu * ll * cos(deg_to_rad(min_b))))
	var min_reach_ang: float = sqrt(maxf(0.01, lu * lu + ll * ll + 2.0 * lu * ll * cos(deg_to_rad(max_b))))
	var max_reach: float = minf(lu + ll - 0.005, max_reach_ang)
	var min_reach: float = maxf(absf(lu - ll) + 0.005, min_reach_ang)

	var clamped: bool = raw_d > max_reach or raw_d < min_reach
	var dist: float = clampf(raw_d, min_reach, max_reach)
	var dir_n: Vector2 = diff / raw_d if raw_d > 0.0001 else Vector2.DOWN
	var base_ang: float = dir_n.angle()

	var cos_a: float = clampf((lu * lu + dist * dist - ll * ll) / (2.0 * lu * dist), -1.0, 1.0)
	var ang_a: float = acos(cos_a)
	var b_sign: float = -1.0 if bend_dir < 0.0 else 1.0
	var upper_ang: float = base_ang - ang_a * b_sign

	var joint: Vector2 = root + Vector2.from_angle(upper_ang) * lu
	var clamped_end: Vector2 = root + dir_n * dist
	var lower_vec: Vector2 = clamped_end - joint
	var lower_ang: float = lower_vec.angle()
	# Точная реконструкция конца кости строго длиной ll (защита от численного дрейфа)
	var end_p: Vector2 = joint + Vector2.from_angle(lower_ang) * ll
	var err_px: float = end_p.distance_to(target)

	return {
		"joint": joint,
		"end": end_p,
		"upper_angle": upper_ang,
		"lower_angle": lower_ang,
		"clamped": clamped,
		"reach_ratio": raw_d / maxf(0.01, lu + ll),
		"error_px": err_px,
		"min_reach": min_reach,
		"max_reach": max_reach,
	}


## Специализированный решатель в вертикальной системе углов скелета Pixel Skinning:
## angle 0 = строго вниз (+Y), +90 = вперёд (+X), -90 = назад (-X).
## bend = +1.0 сгибает колено назад (бедро вперёд, голень назад), bend = -1.0 сгибает вперёд (локоть).
## Возвращает Vector4(a1_deg, a2_deg, clamped_01, error_px) без аллокации словаря!
static func solve_vertical_ik(
	root: Vector2,
	target: Vector2,
	l1: float,
	l2: float,
	bend: float = 1.0,
	min_bend_deg_val: float = 3.0,
	max_bend_deg_val: float = 142.0
) -> Vector4:
	var lu: float = maxf(0.5, l1)
	var ll: float = maxf(0.5, l2)
	var dx: float = target.x - root.x
	var dy: float = target.y - root.y
	var raw_d: float = sqrt(dx * dx + dy * dy)

	var min_b: float = clampf(min_bend_deg_val, 0.5, 168.0)
	var max_b: float = clampf(max_bend_deg_val, min_b + 1.0, 176.0)
	var max_d: float = minf(lu + ll - 0.01, sqrt(maxf(0.01, lu * lu + ll * ll + 2.0 * lu * ll * cos(deg_to_rad(min_b)))))
	var min_d: float = maxf(absf(lu - ll) + 0.01, sqrt(maxf(0.01, lu * lu + ll * ll + 2.0 * lu * ll * cos(deg_to_rad(max_b)))))

	var clamped: float = 1.0 if (raw_d > max_d or raw_d < min_d) else 0.0
	var d: float = clampf(raw_d, min_d, max_d)
	var dir_x: float = dx / raw_d if raw_d > 0.0001 else 0.0
	var dir_y: float = dy / raw_d if raw_d > 0.0001 else 1.0

	# Ограниченная целевая точка (исправляет ошибку вычисления a2 по неограниченной цели!)
	var clamped_tx: float = root.x + dir_x * d
	var clamped_ty: float = root.y + dir_y * d

	var base: float = rad_to_deg(atan2(dir_x, dir_y))
	var cos_a: float = clampf((lu * lu + d * d - ll * ll) / (2.0 * lu * d), -1.0, 1.0)
	var alpha: float = rad_to_deg(acos(cos_a))
	var b_sign: float = -1.0 if bend < 0.0 else 1.0
	var a1: float = base + alpha * b_sign

	var r1: float = deg_to_rad(a1)
	var mid_x: float = root.x + sin(r1) * lu
	var mid_y: float = root.y + cos(r1) * lu
	var a2: float = rad_to_deg(atan2(clamped_tx - mid_x, clamped_ty - mid_y))

	var r2: float = deg_to_rad(a2)
	var end_x: float = mid_x + sin(r2) * ll
	var end_y: float = mid_y + cos(r2) * ll
	var err: float = Vector2(end_x - target.x, end_y - target.y).length()
	return Vector4(a1, a2, clamped, err)


func set_world_target(world_pos: Vector2) -> void:
	target_position = to_local(world_pos)


func get_joint_local() -> Vector2:
	return _joint_local


func get_end_local() -> Vector2:
	return _end_local


func is_clamped() -> bool:
	return _last_clamped


func get_error_px() -> float:
	return _last_error_px


func solve() -> void:
	var tgt_local: Vector2 = target_position
	if target_node_path != NodePath("") and is_inside_tree():
		var tn: Node2D = get_node_or_null(target_node_path) as Node2D
		if tn != null:
			tgt_local = to_local(tn.global_position)

	var res: Dictionary = solve_two_bone(Vector2.ZERO, tgt_local, upper_length, lower_length, bend_direction, min_bend_deg, max_bend_deg)
	_joint_local = res["joint"] as Vector2
	_end_local = res["end"] as Vector2
	_last_clamped = bool(res["clamped"])
	_last_error_px = float(res["error_px"])

	if is_inside_tree():
		var ub: Node2D = get_node_or_null(upper_bone_path) as Node2D
		if ub != null:
			ub.position = Vector2.ZERO
			ub.rotation = float(res["upper_angle"])
		var lb: Node2D = get_node_or_null(lower_bone_path) as Node2D
		if lb != null:
			lb.position = PFGrid.snap_vec2(_joint_local) if snap_to_pixel else _joint_local
			lb.rotation = float(res["lower_angle"])

	queue_redraw()


func _process(_delta: float) -> void:
	if manual_update:
		return
	solve()


func _draw() -> void:
	if not draw_pixel_limb:
		return
	var j: Vector2 = PFGrid.snap_vec2(_joint_local) if snap_to_pixel else _joint_local
	var e: Vector2 = PFGrid.snap_vec2(_end_local) if snap_to_pixel else _end_local
	PFDrawUtil.draw_pixel_outlined_limb(self, Vector2.ZERO, j, limb_color, outline_color, limb_thickness, limb_highlight)
	PFDrawUtil.draw_pixel_outlined_limb(self, j, e, limb_color, outline_color, maxi(1, limb_thickness - 1), limb_highlight)
	PFDrawUtil.draw_pixel_circle(self, e, 1, joint_color, outline_color)
