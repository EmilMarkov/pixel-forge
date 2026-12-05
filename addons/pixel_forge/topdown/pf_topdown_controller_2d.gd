@tool
class_name PFTopDownController2D
extends CharacterBody2D
## Universal Top-Down 2D / 3/4 Pixel Character Controller (Pixel Forge v2.0).
##
## Features:
## - Smooth acceleration/friction with normalized diagonal speed (no 1.414x diagonal boost);
## - 4-dir, 8-dir, or free-analog facing with quantized directional keys ("down"/"up"/"left"/"right" or 8-way);
## - Dash with cooldown, input buffer, and invincible/dash window callbacks;
## - Optional elevation level (`elevation_level`) for multi-tier bridges/stairs;
## - Automatic sync to child `PFLayeredAnimator2D`, `PFCombatComponent`, and `PFJuiceCamera2D` 2D look-ahead.

signal facing_changed(new_direction: Vector2, direction_key: String)
signal dash_started(direction: Vector2)
signal dash_finished()
signal elevation_changed(old_level: int, new_level: int)

enum MovementSnapMode {
	FREE_ANALOG = 0,
	EIGHT_DIR = 1,
	FOUR_DIR = 2,
}

@export_group("Movement")
@export_range(20.0, 400.0, 4.0) var move_speed: float = 96.0
@export_range(100.0, 2400.0, 25.0) var acceleration: float = 900.0
@export_range(100.0, 2400.0, 25.0) var friction: float = 1100.0
@export var movement_snap_mode: MovementSnapMode = MovementSnapMode.FREE_ANALOG
@export var pixel_snap_position: bool = false

@export_group("Dash")
@export var dash_enabled: bool = true
@export_range(80.0, 600.0, 10.0) var dash_speed: float = 240.0
@export_range(0.05, 0.5, 0.01) var dash_duration_sec: float = 0.14
@export_range(0.05, 2.0, 0.05) var dash_cooldown_sec: float = 0.45

@export_group("Input Actions (optional — leave empty for AI/script-driven actors)")
@export var enable_player_input: bool = false
@export var action_left: StringName = &"ui_left"
@export var action_right: StringName = &"ui_right"
@export var action_up: StringName = &"ui_up"
@export var action_down: StringName = &"ui_down"
@export var action_dash: StringName = &""

@export_group("Bindings & Clips")
@export var animator_path: NodePath = NodePath("")
@export var idle_clip: String = "idle"
@export var move_clip: String = "walk"
@export var dash_clip: String = "dash"
@export var auto_manage_ysort: bool = true

var facing_direction: Vector2 = Vector2.DOWN
var elevation_level: int = 0
var external_move_input: Vector2 = Vector2.ZERO

var _animator: PFLayeredAnimator2D = null
var _combat: PFCombatComponent = null
var _dash_remaining: float = 0.0
var _dash_cooldown: float = 0.0
var _dash_dir: Vector2 = Vector2.DOWN
var _external_impulse: Vector2 = Vector2.ZERO
var _last_dir_key: String = "down"


func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	if auto_manage_ysort:
		y_sort_enabled = false # Parent YSort container sorts CharacterBody2D by global_position.y
	if Engine.is_editor_hint():
		return
	_resolve_bindings()


func _resolve_bindings() -> void:
	if animator_path != NodePath("") and has_node(animator_path):
		_animator = get_node(animator_path) as PFLayeredAnimator2D
	if _animator == null:
		for ch in get_children():
			if ch is PFLayeredAnimator2D:
				_animator = ch as PFLayeredAnimator2D
				break
	for ch in get_children():
		if ch is PFCombatComponent:
			_combat = ch as PFCombatComponent
			_combat.projection_mode = 1
			break


func set_move_input(input_vec: Vector2) -> void:
	external_move_input = input_vec


func request_dash(dir: Vector2 = Vector2.ZERO) -> bool:
	if not dash_enabled or _dash_remaining > 0.0 or _dash_cooldown > 0.0:
		return false
	var d: Vector2 = dir.normalized() if dir.length_squared() > 0.001 else facing_direction
	if d.length_squared() < 0.001:
		d = Vector2.DOWN
	_dash_dir = d
	_dash_remaining = maxf(0.02, dash_duration_sec)
	_dash_cooldown = dash_duration_sec + maxf(0.0, dash_cooldown_sec)
	set_facing_direction(d)
	dash_started.emit(d)
	if _animator != null and is_instance_valid(_animator) and _animator.has_clip(dash_clip):
		_animator.play_oneshot(dash_clip)
	return true


func is_dashing() -> bool:
	return _dash_remaining > 0.0


func apply_knockback(impulse: Vector2) -> void:
	_external_impulse += impulse


func set_elevation(new_level: int) -> void:
	if new_level == elevation_level:
		return
	var old_l: int = elevation_level
	elevation_level = new_level
	z_index = elevation_level * 10
	elevation_changed.emit(old_l, new_level)


func set_facing_direction(dir: Vector2) -> void:
	if dir.length_squared() < 0.0001:
		return
	var norm: Vector2 = _quantize_vector(dir.normalized())
	facing_direction = norm
	var dkey: String = get_direction_key()
	if _animator != null and is_instance_valid(_animator):
		_animator.set_facing_direction(facing_direction)
	if _combat != null and is_instance_valid(_combat):
		_combat.set_facing_direction(facing_direction)
	if dkey != _last_dir_key:
		_last_dir_key = dkey
		facing_changed.emit(facing_direction, dkey)


func get_direction_key() -> String:
	if _animator != null and is_instance_valid(_animator):
		return _animator.get_direction_key()
	if absf(facing_direction.x) >= absf(facing_direction.y):
		return "left" if facing_direction.x < 0.0 else "right"
	return "up" if facing_direction.y < 0.0 else "down"


func step_movement(dt: float, move_input: Vector2 = Vector2.ZERO) -> Vector2:
	if dt <= 0.0:
		return velocity
	if _dash_cooldown > 0.0:
		_dash_cooldown = maxf(0.0, _dash_cooldown - dt)

	var raw_in: Vector2 = move_input
	if raw_in.length_squared() > 1.0:
		raw_in = raw_in.normalized()
	var snapped_in: Vector2 = _quantize_vector(raw_in) if raw_in.length_squared() > 0.001 else Vector2.ZERO

	if _dash_remaining > 0.0:
		_dash_remaining = maxf(0.0, _dash_remaining - dt)
		velocity = _dash_dir * dash_speed + _external_impulse
		if _dash_remaining <= 0.0:
			dash_finished.emit()
	else:
		if snapped_in.length_squared() > 0.001:
			set_facing_direction(snapped_in)
			var target_v: Vector2 = snapped_in * move_speed
			velocity = velocity.move_toward(target_v, acceleration * dt)
		else:
			velocity = velocity.move_toward(Vector2.ZERO, friction * dt)
		velocity += _external_impulse

	_external_impulse = _external_impulse.move_toward(Vector2.ZERO, friction * 1.4 * dt)

	if is_inside_tree():
		move_and_slide()
		if pixel_snap_position:
			global_position = PFGrid.snap_vec2(global_position)
	else:
		position += velocity * dt

	_sync_animator_and_camera(snapped_in)
	return velocity


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var inp: Vector2 = external_move_input
	if enable_player_input:
		var ix: float = Input.get_axis(action_left, action_right) if (action_left != &"" and action_right != &"") else 0.0
		var iy: float = Input.get_axis(action_up, action_down) if (action_up != &"" and action_down != &"") else 0.0
		if absf(ix) > 0.01 or absf(iy) > 0.01:
			inp = Vector2(ix, iy)
		if action_dash != &"" and Input.is_action_just_pressed(action_dash):
			request_dash(inp)
	step_movement(minf(delta, 0.05), inp)


func _sync_animator_and_camera(move_in: Vector2) -> void:
	if _animator != null and is_instance_valid(_animator) and _dash_remaining <= 0.0:
		var target_clip: String = move_clip if move_in.length_squared() > 0.01 else idle_clip
		if _animator.has_clip(target_clip) and _animator.get_active_clip_name() != target_clip:
			_animator.play(target_clip)
	if is_inside_tree():
		var cam: Camera2D = get_viewport().get_camera_2d() if get_viewport() != null else null
		if cam is PFJuiceCamera2D:
			(cam as PFJuiceCamera2D).set_facing_vector(facing_direction)


func _quantize_vector(v: Vector2) -> Vector2:
	if v.length_squared() < 0.0001:
		return Vector2.ZERO
	match movement_snap_mode:
		MovementSnapMode.FOUR_DIR:
			if absf(v.x) >= absf(v.y):
				return Vector2(signf(v.x), 0.0)
			return Vector2(0.0, signf(v.y))
		MovementSnapMode.EIGHT_DIR:
			var ang: float = roundf(v.angle() / (PI * 0.25)) * (PI * 0.25)
			return Vector2(cos(ang), sin(ang))
	return v
