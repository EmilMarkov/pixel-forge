@tool
class_name PFSecondaryAttach2D
extends Node2D
## Пружинно-инерционный подвес для ушей, плюмажей, кисточек, серёг и подолов одежды.
## Реагирует на ускорение родительской ноды и ветер с квантованием угла для чистоты пиксель-арта.

@export_range(20.0, 420.0, 5.0) var stiffness: float = 170.0
@export_range(1.0, 30.0, 0.5) var damping: float = 9.5
@export_range(0.0, 3.0, 0.05) var inertia_scale: float = 0.85
@export_range(5.0, 80.0, 1.0) var max_angle_deg: float = 42.0
@export_range(1.0, 15.0, 1.0) var angle_quantize_deg: float = 4.0
@export var wind_sway_deg: float = 8.0
@export var wind_freq: float = 3.2

@export_group("Pixel Preview")
@export var draw_attach_preview: bool = true:
	set(v):
		draw_attach_preview = v
		queue_redraw()
@export_range(3, 18, 1) var attach_length_px: int = 8:
	set(v):
		attach_length_px = v
		queue_redraw()
@export var rest_direction: Vector2 = Vector2(-0.5, -0.86)
@export var preview_color: Color = Color("#ff5c7c"):
	set(v):
		preview_color = v
		queue_redraw()
@export var outline_color: Color = Color("#160a14"):
	set(v):
		outline_color = v
		queue_redraw()

var _angle_deg: float = 0.0
var _ang_vel_deg: float = 0.0
var _prev_world_pos: Vector2 = Vector2.ZERO
var _prev_world_vel: Vector2 = Vector2.ZERO
var _has_prev: bool = false
var _time: float = 0.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if is_inside_tree():
		_prev_world_pos = global_position
		_has_prev = true


func add_angular_kick(deg_vel: float) -> void:
	_ang_vel_deg += deg_vel


func get_current_angle_deg() -> float:
	return _angle_deg


func _process(delta: float) -> void:
	if not is_inside_tree():
		return
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return
	_time += dt

	var gpos: Vector2 = global_position
	if not _has_prev:
		_prev_world_pos = gpos
		_has_prev = true
	var vel: Vector2 = (gpos - _prev_world_pos) / dt
	var acc: Vector2 = (vel - _prev_world_vel) / dt
	_prev_world_pos = gpos
	_prev_world_vel = vel

	var wind_target: float = sin(_time * wind_freq) * wind_sway_deg
	var inertia_drive: float = clampf((-vel.x * 0.18 - acc.x * 0.025 + vel.y * 0.10) * inertia_scale, -max_angle_deg, max_angle_deg)
	var spring_acc: float = (wind_target + inertia_drive - _angle_deg) * stiffness - _ang_vel_deg * damping
	_ang_vel_deg += spring_acc * dt
	_angle_deg = clampf(_angle_deg + _ang_vel_deg * dt, -max_angle_deg, max_angle_deg)

	var q_deg: float = roundf(_angle_deg / maxf(1.0, angle_quantize_deg)) * angle_quantize_deg
	rotation = deg_to_rad(q_deg)
	if draw_attach_preview:
		queue_redraw()


func _draw() -> void:
	if not draw_attach_preview:
		return
	var dir: Vector2 = rest_direction.normalized() if rest_direction.length_squared() > 0.01 else Vector2.UP
	var tip: Vector2 = PFGrid.snap_vec2(dir * float(attach_length_px))
	var mid: Vector2 = PFGrid.snap_vec2(tip * 0.55)
	PFDrawUtil.draw_pixel_outlined_limb(self, Vector2.ZERO, mid, preview_color, outline_color, 3)
	PFDrawUtil.draw_pixel_outlined_limb(self, mid, tip, preview_color.lightened(0.18), outline_color, 1)
