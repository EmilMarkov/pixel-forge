@tool
class_name PFHeadLook2D
extends Node2D
## Контроллер поворота головы пиксельного персонажа к цели с квантованием угла (без микро-смазывания).

@export var target_node_path: NodePath = NodePath("")
@export var head_node_path: NodePath = NodePath("")
@export var skeleton_path: NodePath = NodePath("")
@export_range(0.0, 1.0, 0.05) var skeleton_look_weight: float = 0.85
@export var manual_target_world: Vector2 = Vector2.ZERO
@export var use_target_node: bool = true

@export_range(10.0, 75.0, 1.0) var max_up_deg: float = 34.0
@export_range(10.0, 75.0, 1.0) var max_down_deg: float = 28.0
@export_range(1.0, 20.0, 1.0) var turn_speed: float = 10.0
@export_range(1.0, 15.0, 1.0) var angle_quantize_deg: float = 5.0
@export var auto_flip_head: bool = true
@export var draw_gaze_indicator: bool = false
@export var manual_pipeline_mode: bool = false

var _current_angle_rad: float = 0.0
var _looking_left: bool = false
var _cached_sk: PFPixelSkeleton2D = null


func _ready() -> void:
	PFGrid.apply_nearest(self)


func get_look_angle_deg() -> float:
	return rad_to_deg(_current_angle_rad)


func is_looking_left() -> bool:
	return _looking_left


func _process(delta: float) -> void:
	if manual_pipeline_mode:
		return
	step_head_look(delta, null, 1.0)


func step_head_look(delta: float, sk_override: PFPixelSkeleton2D = null, weight_mult: float = 1.0) -> void:
	var tgt: Vector2 = manual_target_world
	if use_target_node and target_node_path != NodePath("") and is_inside_tree():
		var tn: Node2D = get_node_or_null(target_node_path) as Node2D
		if tn != null:
			tgt = tn.global_position

	var diff: Vector2 = tgt - global_position
	if diff.length_squared() < 4.0:
		var sk0: PFPixelSkeleton2D = sk_override if sk_override != null else _resolve_sk()
		if sk0 != null:
			sk0.head_look_weight = 0.0
		return

	_looking_left = diff.x < 0.0
	var abs_x: float = maxf(4.0, absf(diff.x))
	var pitch_deg: float = rad_to_deg(atan2(diff.y, abs_x))
	pitch_deg = clampf(pitch_deg, -max_up_deg, max_down_deg)
	var signed_deg: float = -pitch_deg if _looking_left else pitch_deg
	var target_rad: float = deg_to_rad(signed_deg)
	_current_angle_rad = lerp_angle(_current_angle_rad, target_rad, clampf(delta * turn_speed, 0.0, 1.0))

	var q_deg: float = roundf(rad_to_deg(_current_angle_rad) / maxf(1.0, angle_quantize_deg)) * angle_quantize_deg
	var sk: PFPixelSkeleton2D = sk_override if sk_override != null else _resolve_sk()
	if sk != null:
		sk.head_look_override_deg = -pitch_deg
		sk.head_look_weight = clampf(skeleton_look_weight * weight_mult, 0.0, 1.0)
		return

	var head: Node2D = get_node_or_null(head_node_path) as Node2D if head_node_path != NodePath("") else null
	if head != null:
		head.rotation = deg_to_rad(q_deg)
		if auto_flip_head and head is Sprite2D:
			(head as Sprite2D).flip_h = _looking_left

	if draw_gaze_indicator:
		queue_redraw()


func _resolve_sk() -> PFPixelSkeleton2D:
	if _cached_sk != null and is_instance_valid(_cached_sk):
		return _cached_sk
	if skeleton_path != NodePath("") and has_node(skeleton_path):
		_cached_sk = get_node(skeleton_path) as PFPixelSkeleton2D
	return _cached_sk


func _draw() -> void:
	if not draw_gaze_indicator:
		return
	var dir_x: float = -1.0 if _looking_left else 1.0
	var tip: Vector2 = PFGrid.snap_vec2(Vector2.from_angle(_current_angle_rad) * Vector2(dir_x, 1.0) * 14.0)
	PFDrawUtil.draw_pixel_line(self, Vector2.ZERO, tip, Color(0.55, 0.95, 0.85, 0.75), 1)
