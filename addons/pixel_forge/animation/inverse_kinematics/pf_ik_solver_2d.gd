@tool
class_name PFIKSolver2D
extends Node2D
## Аналитический 2-костный решатель обратной кинематики Pixel Forge:
## Вычисляет точное положение сустава и конца конечности по теореме косинусов,
## обновляет опциональные ноды костей и рисует чёткую пиксельную руку/ногу через PFDrawUtil.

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

@export var target_position: Vector2 = Vector2(14.0, 8.0):
	set(v):
		target_position = v
		solve()

@export var target_node_path: NodePath = NodePath("")
@export var upper_bone_path: NodePath = NodePath("")
@export var lower_bone_path: NodePath = NodePath("")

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


func _ready() -> void:
	PFGrid.apply_nearest(self)
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = unshaded
	solve()


static func solve_two_bone(
	root: Vector2,
	target: Vector2,
	len_upper: float,
	len_lower: float,
	bend_dir: float = 1.0
) -> Dictionary:
	var lu: float = maxf(0.5, len_upper)
	var ll: float = maxf(0.5, len_lower)
	var diff: Vector2 = target - root
	var d: float = diff.length()
	var max_reach: float = maxf(0.05, lu + ll - 0.001)
	var min_reach: float = absf(lu - ll) + 0.001
	var clamped: bool = d > max_reach or d < min_reach
	var dist: float = clampf(d, min_reach, max_reach)
	var dir_n: Vector2 = diff.normalized() if d > 0.0001 else Vector2.RIGHT
	var base_ang: float = dir_n.angle()

	var cos_a: float = clampf((lu * lu + dist * dist - ll * ll) / (2.0 * lu * dist), -1.0, 1.0)
	var ang_a: float = acos(cos_a)
	var b_sign: float = -1.0 if bend_dir < 0.0 else 1.0
	var upper_ang: float = base_ang - ang_a * b_sign

	var joint: Vector2 = root + Vector2.from_angle(upper_ang) * lu
	var end_p: Vector2 = root + dir_n * dist
	var lower_ang: float = (end_p - joint).angle()
	return {
		"joint": joint,
		"end": end_p,
		"upper_angle": upper_ang,
		"lower_angle": lower_ang,
		"clamped": clamped,
	}


func set_world_target(world_pos: Vector2) -> void:
	target_position = to_local(world_pos)


func get_joint_local() -> Vector2:
	return _joint_local


func get_end_local() -> Vector2:
	return _end_local


func solve() -> void:
	var tgt_local: Vector2 = target_position
	if target_node_path != NodePath("") and is_inside_tree():
		var tn: Node2D = get_node_or_null(target_node_path) as Node2D
		if tn != null:
			tgt_local = to_local(tn.global_position)

	var res: Dictionary = solve_two_bone(Vector2.ZERO, tgt_local, upper_length, lower_length, bend_direction)
	_joint_local = res["joint"] as Vector2
	_end_local = res["end"] as Vector2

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
	solve()


func _draw() -> void:
	if not draw_pixel_limb:
		return
	var j: Vector2 = PFGrid.snap_vec2(_joint_local) if snap_to_pixel else _joint_local
	var e: Vector2 = PFGrid.snap_vec2(_end_local) if snap_to_pixel else _end_local
	PFDrawUtil.draw_pixel_outlined_limb(self, Vector2.ZERO, j, limb_color, outline_color, limb_thickness, limb_highlight)
	PFDrawUtil.draw_pixel_outlined_limb(self, j, e, limb_color, outline_color, maxi(1, limb_thickness - 1), limb_highlight)
	PFDrawUtil.draw_pixel_circle(self, e, 1, joint_color, outline_color)
