@tool
class_name PFJuiceCamera2D
extends Camera2D
## Боевая 2D-камера Pixel Forge:
## - Дробная экспоненциальная инерция (_smooth_pos) без залипания/дрожания от округления;
## - Упреждение по взгляду (look_ahead_px);
## - Автоподключение к PFJuiceManager и целочисленный pixel-snap на выходе.

@export var follow_target: NodePath = NodePath("")
@export_range(0.0, 25.0, 0.5) var follow_smooth: float = 8.5
@export var follow_offset: Vector2 = Vector2.ZERO
@export_range(0.0, 64.0, 2.0) var look_ahead_px: float = 22.0
@export_range(1.0, 15.0, 0.5) var look_ahead_smooth: float = 4.5
@export var look_ahead_2d: bool = false ## Включите для Top-Down 2D (упреждение по обеим осям X и Y)
@export var pixel_snap: bool = true

var _shake_offset: Vector2 = Vector2.ZERO
var _target_node: Node2D = null
var _smooth_pos: Vector2 = Vector2.ZERO
var _look_ahead_cur: float = 0.0
var _look_ahead_vec_cur: Vector2 = Vector2.ZERO
var _facing_dir: float = 1.0
var _facing_vec: Vector2 = Vector2.RIGHT
var _initialized: bool = false


func _ready() -> void:
	_smooth_pos = global_position
	_initialized = true
	if follow_target != NodePath("") and has_node(follow_target):
		_target_node = get_node(follow_target) as Node2D
	if not Engine.is_editor_hint():
		call_deferred("_register_with_juice")


func _register_with_juice() -> void:
	var mgr: PFJuiceManager = PFJuiceManager.find(get_tree())
	if mgr != null:
		mgr.register_camera(self)


func set_target(node: Node2D, snap_immediately: bool = false) -> void:
	_target_node = node
	if snap_immediately and node != null:
		_smooth_pos = node.global_position + follow_offset
		global_position = PFGrid.snap_vec2(_smooth_pos) if pixel_snap else _smooth_pos


func set_facing_dir(dir_x: float) -> void:
	if absf(dir_x) > 0.1:
		_facing_dir = signf(dir_x)
		_facing_vec = Vector2(_facing_dir, 0.0)


func set_facing_vector(dir: Vector2) -> void:
	if dir.length_squared() > 0.0025:
		_facing_vec = dir.normalized()
		if absf(_facing_vec.x) > 0.1:
			_facing_dir = signf(_facing_vec.x)


func set_shake_offset(off: Vector2) -> void:
	_shake_offset = PFGrid.snap_vec2(off) if pixel_snap else off
	offset = _shake_offset


func get_shake_offset() -> Vector2:
	return _shake_offset


func get_smooth_position() -> Vector2:
	return _smooth_pos


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var dt: float = minf(delta, 0.05)
	if _target_node == null and follow_target != NodePath("") and has_node(follow_target):
		_target_node = get_node(follow_target) as Node2D
	if _target_node == null or not is_instance_valid(_target_node):
		return

	if not _initialized:
		_smooth_pos = _target_node.global_position + follow_offset
		_initialized = true

	var look_off: Vector2
	if look_ahead_2d:
		var desired_vec: Vector2 = _facing_vec * look_ahead_px
		_look_ahead_vec_cur = PFGrid.damp_vec2(_look_ahead_vec_cur, desired_vec, look_ahead_smooth, dt)
		_look_ahead_cur = _look_ahead_vec_cur.x
		look_off = _look_ahead_vec_cur
	else:
		var desired_ahead: float = _facing_dir * look_ahead_px
		_look_ahead_cur = PFGrid.damp_float(_look_ahead_cur, desired_ahead, look_ahead_smooth, dt)
		look_off = Vector2(_look_ahead_cur, 0.0)
	var goal: Vector2 = _target_node.global_position + follow_offset + look_off

	if follow_smooth <= 0.01:
		_smooth_pos = goal
	else:
		_smooth_pos = PFGrid.damp_vec2(_smooth_pos, goal, follow_smooth, dt)

	global_position = PFGrid.snap_vec2(_smooth_pos) if pixel_snap else _smooth_pos
