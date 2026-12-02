@tool
class_name PFUiPanelTransition
extends Control
## Модуль Д10: Pixel UI Engine — Пиксельно-квантованный контроллер переходов UI-панелей.

signal transition_finished(shown: bool)

enum TransitionMode {
	SLIDE_TOP,
	SLIDE_BOTTOM,
	SLIDE_LEFT,
	FADE_STEPS,
}

@export var mode: TransitionMode = TransitionMode.SLIDE_TOP
@export_range(4.0, 96.0, 2.0) var slide_distance_px: float = 24.0
@export_range(0.05, 1.5, 0.02) var default_duration: float = 0.22
@export_range(2, 8, 1) var fade_steps: int = 4
@export var ignore_time_scale: bool = true

var _rest_pos: Vector2 = Vector2.ZERO
var _rest_captured: bool = false
var _progress: float = 1.0  # 0 = скрыт, 1 = показан
var _target_p: float = 1.0
var _speed: float = 5.0
var _active: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_rest_pos = position
	_rest_captured = true


func show_panel(duration: float = -1.0) -> void:
	if not _rest_captured:
		_rest_pos = position
		_rest_captured = true
	visible = true
	_target_p = 1.0
	_speed = 1.0 / maxf(0.04, duration if duration > 0.0 else default_duration)
	_active = true


func hide_panel(duration: float = -1.0) -> void:
	if not _rest_captured:
		_rest_pos = position
		_rest_captured = true
	_target_p = 0.0
	_speed = 1.0 / maxf(0.04, duration if duration > 0.0 else default_duration)
	_active = true


func _process(delta: float) -> void:
	if not _active:
		return
	var raw_dt: float = delta
	if ignore_time_scale and not Engine.is_editor_hint() and Engine.time_scale > 0.001 and Engine.time_scale < 0.99:
		raw_dt = delta / Engine.time_scale
	var dt: float = clampf(raw_dt, 0.0, 0.05)
	_progress = move_toward(_progress, _target_p, _speed * dt)
	var ease_u: float = _progress * _progress * (3.0 - 2.0 * _progress)
	var inv_u: float = 1.0 - ease_u

	match mode:
		TransitionMode.SLIDE_TOP:
			position = PFGrid.snap_vec2(_rest_pos + Vector2(0.0, -slide_distance_px * inv_u))
		TransitionMode.SLIDE_BOTTOM:
			position = PFGrid.snap_vec2(_rest_pos + Vector2(0.0, slide_distance_px * inv_u))
		TransitionMode.SLIDE_LEFT:
			position = PFGrid.snap_vec2(_rest_pos + Vector2(-slide_distance_px * inv_u, 0.0))
		TransitionMode.FADE_STEPS:
			position = PFGrid.snap_vec2(_rest_pos)

	var qa: float = ceilf(ease_u * float(fade_steps)) / float(fade_steps)
	modulate.a = clampf(qa, 0.0, 1.0)

	if absf(_progress - _target_p) < 0.001:
		_progress = _target_p
		_active = false
		if _target_p <= 0.001:
			visible = false
		transition_finished.emit(_target_p > 0.5)
